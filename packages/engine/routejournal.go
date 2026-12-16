package engine

import (
	"bytes"
	"encoding/json"
	"io"
	"net/netip"
	"strconv"
	"strings"
	"time"

	"golang.org/x/net/dns/dnsmessage"
	"nova.local/engine/internal/policy"
)

// No packet bodies, URL paths, credentials or raw socket errors enter the ring.
const journalSize = 96

type routeJournal struct {
	push         []decision
	events       [journalSize]decision
	count        int
	serial, flow uint64
	link         string
	epoch        uint64
}

func (t *Tunnel) SetRouteNetwork(kind int) {
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	link := map[int]string{1: "wifi", 2: "cellular", 3: "ethernet", 4: "offline"}[kind]
	if link != s.log.link {
		s.log.link = link
		s.invalidatePath()
	}
}

func (t *Tunnel) begin(d *decision, port uint16, host string) {
	s := &t.routes
	s.Lock()
	s.log.flow++
	d.Flow = s.log.flow
	d.Port = port
	d.Link = s.log.link
	d.epoch = s.log.epoch
	s.Unlock()
	d.started = time.Now()
	if host != "" {
		d.Host = journalName(host)
	}
}

func journalName(host string) string {
	// The name must stand on its own. Never salvage pieces of a URL.
	name, err := policy.Domain(host)
	if err != nil {
		return ""
	}
	return name
}

func (t *Tunnel) record(g *generation, d decision) {
	s := &t.routes
	now := time.Now()
	s.Lock()
	defer s.Unlock()
	if g != s.current || d.epoch != s.log.epoch {
		return
	}
	j := &s.log
	// Carry a late SNI/Host observation only within this connection. Matching
	// by IP would wrongly copy a neighbour's name on shared CDN addresses.
	if d.Flow != 0 && d.Port != 53 && (d.Stage == "observed" || ((d.Failed || d.Stage == "reply") && d.Host == "")) {
		for i := 0; i < j.count; i++ {
			prev := &j.events[(j.serial-1-uint64(i))%journalSize]
			if prev.Flow != d.Flow {
				continue
			}
			if d.Stage == "observed" && prev.Host == "" {
				prev.Host = d.Host
				prev.Request = d.Request
				prev.Service = pushService(*prev)
			}
			if (d.Failed || d.Stage == "reply") && prev.Host != "" {
				d.Host = prev.Host
				d.Request = prev.Request
				break
			}
		}
	}
	d.Time = now.UnixMilli()
	if !d.started.IsZero() {
		d.MS = now.Sub(d.started).Milliseconds()
	}
	d.Enabled = g.Enabled
	d.Version = g.Version
	d.ID = j.serial + 1
	d.Service = pushService(d)
	if d.Service != "" {
		if len(j.push) < 24 {
			j.push = append(j.push, decision{})
		}
		copy(j.push[1:], j.push)
		j.push[0] = d
	}
	j.events[j.serial%journalSize] = d
	j.serial++
	if j.count < journalSize {
		j.count++
	}
}
func (t *Tunnel) failed(g *generation, d decision, stage string, err error) {
	d.Failed = true
	d.Stage = stage
	d.Detail = failureKind(err)
	if d.Detail == "" {
		d.Detail = "closed"
	}
	t.record(g, d)
}

func (t *Tunnel) RouteStatus() []byte { return t.routeReport(false, 0) }

// RouteJournal only responds to explicit messages from the containing app.
// A normal status/commit acknowledgement never includes site names.
func (t *Tunnel) RouteJournal(action int) []byte { return t.routeReport(true, action) }
func (t *Tunnel) routeReport(full bool, action int) []byte {
	s := &t.routes
	var status struct {
		Version int64      `json:"version"`
		Enabled bool       `json:"enabled"`
		Events  []decision `json:"events"`
	}
	s.Lock()
	j := &s.log
	if action == 1 {
		j.epoch++
		j.push = nil
		j.events = [journalSize]decision{}
		j.count = 0
	}
	if s.current != nil {
		status.Version = s.current.Version
		status.Enabled = s.current.Enabled
	}
	status.Events = make([]decision, 0, j.count)
	for i := 0; i < j.count; i++ {
		d := j.events[(j.serial-1-uint64(i))%journalSize]
		if !full {
			if d.Version != status.Version || len(status.Events) == 8 {
				break
			}
			d.Host = ""
			d.Address = ""
		}
		status.Events = append(status.Events, d)
	}
	if full && action == 2 {
		status.Events = append([]decision{}, j.push...)
	}
	s.Unlock()
	data, _ := json.Marshal(status)
	return data
}

func requestKind(prefix [][]byte, udp bool, host string) string {
	if len(prefix) == 0 || len(prefix[0]) == 0 {
		return ""
	}
	if udp {
		if host != "" {
			return "QUIC"
		}
		return ""
	}
	if prefix[0][0] == 22 {
		return "TLS"
	}
	for _, method := range []string{"GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "CONNECT", "TRACE"} {
		if bytes.HasPrefix(prefix[0], []byte(method+" ")) {
			return method
		}
	}
	return ""
}
func dnsKind(q dnsmessage.Question) string {
	if v, ok := map[uint16]string{1: "A", 28: "AAAA", 5: "CNAME", 12: "PTR", 15: "MX", 16: "TXT", 33: "SRV", 64: "SVCB", 65: "HTTPS"}[uint16(q.Type)]; ok {
		return v
	}
	return "TYPE" + strconv.Itoa(int(q.Type))
}

func dnsResult(reply []byte, udp bool, id uint16, q dnsmessage.Question) (bool, string) {
	if !udp {
		if len(reply) < 2 {
			return false, "malformed"
		}
		reply = reply[2:]
	}
	var p dnsmessage.Parser
	h, e := p.Start(reply)
	if e != nil || !h.Response {
		return false, "malformed"
	}
	if h.ID != id {
		return false, "mismatch"
	}
	if h.RCode == dnsmessage.RCodeServerFailure {
		return false, "servfail"
	}
	if h.RCode == dnsmessage.RCodeRefused {
		return false, "refused-dns"
	}
	got, e := p.Question()
	if e != nil || got.Type != q.Type || got.Class != q.Class || !strings.EqualFold(got.Name.String(), q.Name.String()) {
		return false, "mismatch"
	}
	if h.Truncated {
		return true, "truncated"
	}
	if h.RCode == dnsmessage.RCodeNameError {
		return true, "nxdomain"
	}
	if h.RCode != dnsmessage.RCodeSuccess {
		return true, "rcode-" + strconv.Itoa(int(h.RCode))
	}
	if len(reply) >= 8 && reply[6] == 0 && reply[7] == 0 {
		return true, "empty"
	}
	return true, ""
}

// For IP matches and full VPN mode, the relay normally dials immediately.
// Look only at the first available bytes without delaying or redirecting it.
type firstRead struct {
	io.Reader
	seen bool
	note func([]byte)
}

func (r *firstRead) Read(b []byte) (int, error) {
	n, err := r.Reader.Read(b)
	if n > 0 && !r.seen {
		r.seen = true
		r.note(b[:n])
	}
	return n, err
}

func (t *Tunnel) observeFirst(g *generation, d decision, packet []byte, udp bool) {
	if len(packet) == 0 {
		return
	}
	var host string
	if d.Port == 53 {
		if !udp {
			if len(packet) < 2 {
				return
			}
			packet = packet[2:]
		}
		var p dnsmessage.Parser
		h, e := p.Start(packet)
		if e != nil || h.Response {
			return
		}
		q, e := p.Question()
		if e != nil {
			return
		}
		d.Transport = "DNS/" + d.Transport
		host = q.Name.String()
		d.Request = dnsKind(q)
	} else {
		if udp {
			if len(packet) < 6 || packet[0]&0xc0 != 0xc0 {
				return
			}
			host, _ = sniffQUIC(packet)
		} else {
			host, _ = inspectStream(packet)
		}
		d.Request = requestKind([][]byte{packet}, udp, host)
	}
	if d.Request == "" {
		return
	}
	d.Stage = "observed"
	d.Host = journalName(host)
	t.record(g, d)
}

// Only recognize the APNs service by a matching name. Apple address space
// plus TCP 5223 is a candidate, never proof of a delivered notification.
var apnsRanges = []netip.Prefix{
	netip.MustParsePrefix("17.0.0.0/8"), netip.MustParsePrefix("2620:149:a44::/48"),
	netip.MustParsePrefix("2403:300:a42::/48"), netip.MustParsePrefix("2403:300:a51::/48"), netip.MustParsePrefix("2a01:b740:a42::/48"),
}

func pushService(d decision) string {
	name := d.Host
	switch {
	case name == "init.push.apple.com":
		return "init"
	case name == "api.push.apple.com" || name == "api.sandbox.push.apple.com":
		return "sender"
	case name == "push.apple.com" || strings.HasSuffix(name, ".push.apple.com"):
		part := strings.TrimSuffix(name, ".push.apple.com")
		if strings.Trim(part, "0123456789-") == "courier" {
			return "courier"
		}
		return "push"
	case name == "" && d.Port == 5223 && d.Transport == "TCP":
		addr, err := netip.ParseAddr(d.Address)
		if err == nil {
			for _, prefix := range apnsRanges {
				if prefix.Contains(addr) {
					return "candidate"
				}
			}
		}
	}
	return ""
}
