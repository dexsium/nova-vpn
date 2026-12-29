package engine

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/netip"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/protocol"
	xhttp "github.com/xtls/xray-core/common/protocol/http"
	"github.com/xtls/xray-core/common/protocol/quic"
	xtls "github.com/xtls/xray-core/common/protocol/tls"
	"github.com/xtls/xray-core/common/session"
	"github.com/xtls/xray-core/core"
	"golang.org/x/net/dns/dnsmessage"
	"nova.local/engine/internal/policy"
)

// One immutable snapshot per connection. Never cache DNS answers as IP rules:
// unrelated origins may share the same CDN address.
type generation struct {
	*policy.Rules
	ctx    context.Context
	cancel context.CancelFunc
}
type routeState struct {
	sync.Mutex
	current *generation
	next    *policy.Rules
	log     routeJournal
	reply   *atomic.Bool
	health  *internetCheck
}

// Each path gets its own flag. Late replies to flows opened on a previous
// network or rule set can only update the retired flag.
func (t *Tunnel) replyFlag(g *generation) *atomic.Bool {
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	if g != s.current || s.log.link == "offline" {
		return nil
	}
	if s.reply == nil {
		s.reply = new(atomic.Bool)
	}
	return s.reply
}

// HasReply is passive first-byte telemetry only. It cannot confirm internet access.
func (t *Tunnel) HasReply() bool {
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	return s.reply != nil && s.reply.Load() && t.ctx.Err() == nil
}

func (t *Tunnel) flowReplyFlag(g *generation, d decision, ip netip.Addr) *atomic.Bool {
	if d.Route != "vpn" || (!g.Enabled && t.profile.rules) || d.Port == 53 || d.Port == 853 || !ip.IsGlobalUnicast() || ip.IsPrivate() {
		return nil
	}
	return t.replyFlag(g)
}

type decision struct {
	Address string `json:"address,omitempty"`
	Service string `json:"service,omitempty"`
	started time.Time
	epoch   uint64
	ID      uint64 `json:"id"`
	Flow    uint64 `json:"flow"`
	Time    int64  `json:"time"`
	MS      int64  `json:"ms"`
	Port    uint16 `json:"port"`
	Version int64  `json:"version"`
	Enabled bool   `json:"enabled"`
	Host    string `json:"host"`
	Link    string `json:"link"`
	Stage   string `json:"stage"`
	Request string `json:"request"`

	Family string `json:"family,omitempty"`
	Bound  bool   `json:"bound,omitempty"`

	Detail    string `json:"detail,omitempty"`
	ReplySeen *bool  `json:"replySeen,omitempty"`

	Route     string `json:"route"`
	Reason    string `json:"reason"`
	Transport string `json:"transport"`
	Failed    bool   `json:"failed"`
}

func (t *Tunnel) generation() *generation {
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	if s.current == nil {
		ctx, cancel := context.WithCancel(t.ctx)
		s.current = &generation{&policy.Rules{}, ctx, cancel}
	}
	return s.current
}

// PrepareRules validates the whole candidate before the provider persists it.
func (t *Tunnel) PrepareRules(data []byte) bool {
	if t.telegram != nil {
		return false
	}
	rules, err := policy.Compile(data)
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	s.next = nil
	if err != nil || t.ctx.Err() != nil || (s.current != nil && rules.Version <= s.current.Version) {
		return false
	}
	s.next = rules
	return true
}

func (t *Tunnel) CommitRules(version int64) bool {
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	if s.next == nil || s.next.Version != version || t.ctx.Err() != nil {
		return false
	}
	prev := s.current
	ctx, cancel := context.WithCancel(t.ctx)
	s.current = &generation{s.next, ctx, cancel}
	s.invalidatePath()
	s.next = nil
	// Invalidate existing sockets too, including direct UDP flows.
	if prev != nil {
		prev.cancel()
	}
	return true
}

func choose(r *policy.Rules, ip netip.Addr, name, transport string) decision {
	d := decision{Route: "vpn", Transport: transport}
	d.Family = addressFamily(ip)
	d.Address = ip.String()
	switch {
	case !r.Enabled:
		d.Reason = "all"
	case r.IP(ip):
		d.Reason = "ip"
	case r.Domain(name):
		d.Reason = "domain"
	default:
		d.Route = "direct"
		d.Reason = "default"
	}
	return d
}

type profileRouting struct {
	primary    string
	rules, dns bool
}

func (p profileRouting) handlesDNS(ip netip.Addr, port uint16) bool {
	return p.dns && port == 53 && (ip == novaDNS4 || ip == novaDNS6)
}

// Read the policy on every flow, not just at tunnel start. Committing a new
// whitelist cancels the old generation including connections to the resolver.
func (p profileRouting) context(ctx context.Context, whitelist bool, ip netip.Addr, port uint16) context.Context {
	return p.contextDNS(ctx, whitelist, port, p.handlesDNS(ip, port))
}

func (p profileRouting) contextDNS(ctx context.Context, whitelist bool, port uint16, profileDNS bool) context.Context {
	if p.primary == "" {
		return ctx
	}
	if whitelist {
		// Direct destinations were already handled outside Xray. A provider
		// route to freedom must never override an explicit VPN decision.
		return session.SetForcedOutboundTagToContext(ctx, p.primary)
	}
	if profileDNS {
		return session.SetForcedOutboundTagToContext(ctx, "nova-profile-dns")
	}
	if p.rules {
		ctx = session.ContextWithInbound(ctx, &session.Inbound{Tag: "nova-packets"})
	}
	if p.rules && port != 53 {
		// PacketTunnel supplies an IP. Inspect the domain for routing only,
		// keeping the original destination when dispatching the connection.
		ctx = session.ContextWithContent(ctx, &session.Content{SniffingRequest: session.SniffingRequest{
			Enabled: true, RouteOnly: true, OverrideDestinationForProtocol: []string{"http", "tls", "quic"},
		}})
	}
	return ctx
}

// Only ordinary packetFlow traffic passes here. The selected outbound's own
// sockets and the existing diagnostic connection never re-enter this selector.
func (t *Tunnel) connect(ctx context.Context, g *generation, ip netip.Addr, port uint16, udp bool, d *decision) (net.Conn, error) {
	network := "tcp"
	if udp {
		network = "udp"
	}
	var c net.Conn
	var err error
	if ip.Is4In6() || !ip.IsValid() || ip.IsUnspecified() || port == 0 || (t.stub4.IsValid() && t.isDNSStub(ip) && port != 53) {
		err = errors.New("invalid destination")
	} else if t.telegram != nil {
		if udp {
			err = errors.New("Telegram only supports TCP")
		} else {
			c, err = t.telegram.Dial(ctx, netip.AddrPortFrom(ip, port))
		}
	} else if d.Route == "direct" {
		// Dial the packet's original IP, never a hostname supplied by the payload.
		dial := t.dialDirect
		if dial == nil {
			dial = openDirect
		}
		index := int(t.physical.Load())
		d.Bound = index > 0
		c, err = dial(ctx, network, netip.AddrPortFrom(t.dnsTarget(ip), port), index)
	} else {
		target := t.dnsTarget(ip)
		addr := xnet.IPAddress(target.AsSlice())
		dst := xnet.TCPDestination(addr, xnet.Port(port))
		if udp {
			dst = xnet.UDPDestination(addr, xnet.Port(port))
		}
		if t.nova != nil {
			c, err = t.nova.Dial(ctx, network, dst.NetAddr())
		} else {
			c, err = core.Dial(t.profile.contextDNS(ctx, g.Enabled, port, t.handlesProfileDNS(ip, port)), t.core, dst)
		}
	}
	d.Stage = "dial"
	d.Failed = err != nil
	d.Detail = failureKind(err)
	// A DNS socket alone doesn't tell us whether the resolver replied.
	if !strings.HasPrefix(d.Transport, "DNS/") {
		t.record(g, *d)
	}
	return c, err
}

const maxHello = 32768

var ambiguous = errors.New("incomplete destination")

// Buffer a complete header before dialing. Coalesce fragmented TLS records
// for the parser only. Replay the original bytes, including any body, once.
func inspectStream(data []byte) (string, bool) {
	if data[0] == 22 {
		var hello []byte
		for len(data) >= 5 {
			if data[0] != 22 || data[1] != 3 {
				return "", true
			}
			n := int(binary.BigEndian.Uint16(data[3:5]))
			if len(data) < 5+n {
				return "", false
			}
			hello = append(hello, data[5:5+n]...)
			data = data[5+n:]
			if len(hello) >= 4 {
				if hello[0] != 1 {
					return "", true
				}
				size := 4 + (int(hello[1]) << 16) + (int(hello[2]) << 8) + int(hello[3])
				if len(hello) >= size {
					var h xtls.SniffHeader
					if xtls.ReadClientHello(hello[:size], &h) == nil {
						return h.Domain(), true
					}
					return "", true
				}
			}
		}
		return "", false
	}
	for _, method := range []string{"GET ", "POST ", "PUT ", "HEAD ", "OPTIONS ", "DELETE ", "PATCH ", "TRACE ", "CONNECT "} {
		if bytes.HasPrefix([]byte(method), data) {
			return "", false
		}
		if !bytes.HasPrefix(data, []byte(method)) {
			continue
		}
		end := bytes.Index(data, []byte("\r\n\r\n"))
		if end < 0 {
			return "", false
		}
		h, e := xhttp.SniffHTTP(data[:end+4], context.Background())
		if e == nil {
			return h.Domain(), true
		}
		break
	}
	return "", true
}
func sniffQUIC(data []byte) (host string, more bool) {
	defer func() {
		if recover() != nil {
			host = ""
			more = true
		}
	}()
	h, e := quic.SniffQUIC(bytes.Clone(data))
	if e == nil {
		return h.Domain(), false
	}
	return "", errors.Is(e, protocol.ErrProtoNeedMoreData)
}

func inspect(c net.Conn, udp bool) (string, [][]byte, error) {
	defer c.SetReadDeadline(time.Time{})
	c.SetReadDeadline(time.Now().Add(time.Second))
	var data []byte
	var packets [][]byte
	for len(data) < maxHello && len(packets) < 8 {
		size := 4096
		if udp {
			size = 65535
		}
		part := make([]byte, size)
		n, e := c.Read(part)
		if n == 0 {
			if timeout, ok := e.(net.Error); ok && timeout.Timeout() && len(data) == 0 && !udp {
				return "", nil, nil
			}
			return "", nil, ambiguous
		}
		if len(data) == 0 {
			c.SetReadDeadline(time.Now().Add(4 * time.Second))
		}
		if udp {
			packets = append(packets, bytes.Clone(part[:n]))
			if len(packets) == 1 && (n < 6 || part[0]&0xc0 != 0xc0) {
				return "", packets, nil
			}
			data = append(data, part[:n]...)
			name, more := sniffQUIC(data)
			if !more {
				return name, packets, nil
			}
		} else {
			data = append(data, part[:n]...)
			name, done := inspectStream(data)
			if done {
				return name, [][]byte{data}, nil
			}
		}
	}
	return "", nil, ambiguous
}

func dnsFrame(c net.Conn, udp bool) ([]byte, error) {
	if udp {
		b := make([]byte, 65535)
		n, e := c.Read(b)
		return b[:n], e
	}
	var size [2]byte
	if _, e := io.ReadFull(c, size[:]); e != nil {
		return nil, e
	}
	b := make([]byte, 2+int(binary.BigEndian.Uint16(size[:])))
	copy(b, size[:])
	_, e := io.ReadFull(c, b[2:])
	return b, e
}

// DNS resolvers reuse a single socket for unrelated names. Select independently
// for each question rather than pinning the first question's route.
// iOS can send A and AAAA on one UDP socket. A lost answer must not hold
// up every other query on that socket. Keep TCP framing ordered.
func (t *Tunnel) relayDNS(g *generation, c net.Conn, ip netip.Addr, port uint16, udp bool) {
	slots := make(chan struct{}, 4)
	var scratch []byte
	if udp {
		// Reuse a single receive buffer across idle polls and hand
		// each concurrent worker only its compact question.
		scratch = make([]byte, 65535)
	}
	for g.ctx.Err() == nil {
		// Many stubs open a fresh source port per DNS question. A UDP
		// mapping can be recreated on the next datagram. Do not retain it
		// for TCP's 30s idle interval or close it under an outstanding reply.
		idle := 30 * time.Second
		if udp {
			idle = dnsIdle
		}
		c.SetReadDeadline(time.Now().Add(idle))
		var b []byte
		var e error
		if udp {
			var n int
			n, e = c.Read(scratch)
			if e == nil {
				b = bytes.Clone(scratch[:n])
			}
		} else {
			b, e = dnsFrame(c, false)
		}
		if e != nil {
			var timeout net.Error
			if udp && len(slots) != 0 && errors.As(e, &timeout) && timeout.Timeout() {
				continue
			}
			return
		}
		if !udp {
			if !t.answerDNS(g, c, ip, port, false, b) {
				return
			}
			continue
		}
		select {
		case slots <- struct{}{}:
			go func(packet []byte) { defer func() { <-slots }(); t.answerDNS(g, c, ip, port, true, packet) }(b)
		case <-g.ctx.Done():
			return
		}
	}
}

func (t *Tunnel) answerDNS(g *generation, c net.Conn, ip netip.Addr, port uint16, udp bool, b []byte) bool {
	query := b
	transport := "DNS/UDP"
	if !udp {
		query = b[2:]
		transport = "DNS/TCP"
	}
	var parser dnsmessage.Parser
	header, e := parser.Start(query)
	if e != nil || header.Response || binary.BigEndian.Uint16(query[4:]) != 1 {
		return true
	}
	q, e := parser.Question()
	if e != nil {
		return true
	}
	d := choose(g.Rules, ip, q.Name.String(), transport)
	t.begin(&d, port, q.Name.String())
	d.Request = dnsKind(q)
	servers := t.dnsServers(g, ip, port, d)
	direct := d.Route == "direct" && port == 53 && t.isDNSStub(ip)
	for _, server := range servers {
		if g.ctx.Err() != nil {
			return false
		}
		attempt := d
		attempt.Family = addressFamily(server)
		attempt.Address = server.String()
		attempt.Bound = d.Route == "direct" && t.physical.Load() > 0
		if direct {
			attempt.Reason = "nova-dns"
			if server != t.dnsTarget(ip) {
				attempt.Reason = "network-dns"
			}
		}
		wait := 6 * time.Second
		if direct {
			wait = 800 * time.Millisecond
		}
		reply, ok := t.dnsAttempt(g, server, port, udp, b, attempt, wait, header.ID, q)
		if ok {
			_, err := c.Write(reply)
			if err != nil {
				t.failed(g, attempt, "deliver", err)
			}
			return err == nil
		}
		if !direct || !udp || g.ctx.Err() != nil {
			continue
		}
		// Some mobile paths drop UDP/53. Retry the same server over direct
		// TCP only. Never hand a direct question to the VPN outbound.
		attempt.Transport = "DNS/TCP"
		frame := make([]byte, len(query)+2)
		binary.BigEndian.PutUint16(frame, uint16(len(query)))
		copy(frame[2:], query)
		answer, ok := t.dnsAttempt(g, server, port, false, frame, attempt, 900*time.Millisecond, header.ID, q)
		if !ok {
			continue
		}
		var err error
		payload := answer[2:]
		if len(payload) > 512 {
			// Return a valid truncated response. The stub can repeat over TCP.
			msg := dnsmessage.Message{Header: dnsmessage.Header{ID: header.ID, Response: true, Truncated: true, RecursionDesired: header.RecursionDesired, RecursionAvailable: true}, Questions: []dnsmessage.Question{q}}
			payload, err = msg.Pack()
			if err != nil {
				return true
			}
		}
		_, err = c.Write(payload)
		if err != nil {
			t.failed(g, attempt, "deliver", err)
		}
		return err == nil
	}
	return true
}
func (t *Tunnel) dnsAttempt(g *generation, ip netip.Addr, port uint16, udp bool, b []byte, d decision, timeout time.Duration, id uint16, q dnsmessage.Question) ([]byte, bool) {
	d.started = time.Now()
	ctx, cancel := context.WithTimeout(g.ctx, timeout)
	defer cancel()
	fail := func(stage string, err error) ([]byte, bool) {
		if ctx.Err() != nil {
			err = ctx.Err()
		}
		t.failed(g, d, stage, err)
		return nil, false
	}
	conn, e := t.connect(ctx, g, ip, port, udp, &d)
	if e != nil {
		return fail("dial", e)
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	if _, e = conn.Write(b); e != nil {
		return fail("send", e)
	}
	reply, e := dnsFrame(conn, udp)
	if e != nil {
		return fail("read", e)
	}
	ok, detail := dnsResult(reply, udp, id, q)
	d.Stage = "dns"
	d.Detail = detail
	d.Failed = !ok || detail == "nxdomain" || strings.HasPrefix(detail, "rcode-")
	t.record(g, d)
	return reply, ok
}

// Only the resolvers installed by Nova are eligible. Never redirect queries
// explicitly addressed to another DNS server or any query selected for VPN.
var readNetworkDNS = func() []netip.Addr { return nil }

var novaDNS4 = netip.MustParseAddr("1.1.1.1")
var novaDNS6 = netip.MustParseAddr("2606:4700:4700::1111")

func (t *Tunnel) dnsServers(g *generation, ip netip.Addr, port uint16, d decision) []netip.Addr {
	if d.Route != "direct" || port != 53 || !t.isDNSStub(ip) {
		return []netip.Addr{ip}
	}
	ip = t.dnsTarget(ip)
	var list []netip.Addr
	seen := map[netip.Addr]bool{ip: true}
	t.dnsMu.RLock()
	defer t.dnsMu.RUnlock()
	for _, a := range t.networkDNS {
		if !seen[a] && !g.IP(a) && !t.isDNSStub(a) {
			list = append(list, a)
			seen[a] = true
		}
	}
	return append(list, ip)
}

func validDNS(reply []byte, udp bool, id uint16, question dnsmessage.Question) bool {
	ok, _ := dnsResult(reply, udp, id, question)
	return ok
}

// RefreshResolvers drops stale Wi-Fi DNS when the underlying interface changes.
func (t *Tunnel) RefreshResolvers() {
	servers := readNetworkDNS()
	t.dnsMu.Lock()
	t.networkDNS = servers
	t.dnsMu.Unlock()
}

func addressFamily(ip netip.Addr) string {
	if ip.Is4() {
		return "IPv4"
	}
	return "IPv6"
}
