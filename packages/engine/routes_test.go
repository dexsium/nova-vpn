package engine

import (
	"bufio"
	"context"
	"crypto/tls"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/netip"
	"strings"
	"testing"
	"time"

	"golang.org/x/net/dns/dnsmessage"
	"gvisor.dev/gvisor/pkg/tcpip"
	"gvisor.dev/gvisor/pkg/tcpip/stack"
	"nova.local/engine/internal/policy"
)

func TestRuleParsing(t *testing.T) {
	names := policy.Parse("domains", " # a\r\nПРИМЕР.РФ.\nexample.com\nEXAMPLE.com. # comment\n// skip\n*.example.com\nhttps://no.test\ninvalid..com\n192.0.2.1\nplaystation", nil)
	if strings.Join(names.Values, ",") != "xn--e1afmkfd.xn--p1ai,example.com,playstation" || len(names.Issues) != 4 || names.Issues[0].Line != 6 || names.Duplicates != 1 {
		t.Fatal(names)
	}
	ips := policy.Parse("ips", "192.0.2.3 - 192.0.2.17\n2001:0db8::1/124\n192.0.2.2-192.0.2.1\n::1-192.0.2.3\n2001:db8::/129\n192.0.2.5/0\n198.51.100.1/32\n198.51.100.1\n::ffff:203.0.113.1", nil)
	if len(ips.Issues) != 4 || ips.Duplicates != 1 || len(ips.Values) != 4 {
		t.Fatal(ips)
	}
	data, _ := json.Marshal(policy.Snapshot{Version: 1, Enabled: true, Domains: names.Values, IPs: ips.Values})
	r, e := policy.Compile(data)
	if e != nil {
		t.Fatal(e)
	}
	for host, want := range map[string]bool{"example.com": true, "other-example.com": false, "api.Example.COM.": true, "example.com.test": false, "www.пример.РФ": true, "playstation": true} {
		if r.Domain(host) != want {
			t.Error(host)
		}
	}
	for raw, want := range map[string]bool{"192.0.2.2": false, "192.0.2.3": true, "192.0.2.17": true, "192.0.2.18": false, "2001:db8::f": true, "2001:db8::10": false, "::ffff:203.0.113.1": true, "203.0.113.1": false} {
		if r.IP(netip.MustParseAddr(raw)) != want {
			t.Error(raw)
		}
	}
}

func TestStreamHost(t *testing.T) {
	a, b := net.Pipe()
	defer a.Close()
	defer b.Close()
	client := tls.Client(a, &tls.Config{ServerName: "api.example.com"})
	go client.Handshake()
	name, packets, e := inspect(b, false)
	if e != nil || name != "api.example.com" {
		t.Fatal(e, name)
	}
	buf := packets[0]
	if _, done := inspectStream(buf[:8]); done {
		t.Fatal("truncated hello")
	}
	req := []byte("GET / HTTP/1.1\r\nHost: site.test:443\r\n\r\nHost: body.test\r\n")
	if h, done := inspectStream(req); !done || h != "site.test" {
		t.Fatal(h)
	}
}

func routeListener(t *testing.T, label string) *net.TCPListener {
	l, e := net.ListenTCP("tcp4", &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1)})
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { l.Close() })
	go func() {
		for {
			c, e := l.Accept()
			if e != nil {
				return
			}
			go func() {
				defer c.Close()
				c.SetDeadline(time.Now().Add(2 * time.Second))
				r := bufio.NewReader(c)
				for {
					line, e := r.ReadString('\n')
					if e != nil {
						return
					}
					if line == "\r\n" {
						break
					}
				}
				fmt.Fprintln(c, label)
			}()
		}
	}()
	return l
}
func TestLiveRouting(t *testing.T) {
	plain := routeListener(t, "direct")
	vpn := routeListener(t, "vpn")
	tunnel, e := Start([]byte(fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"freedom","settings":{"redirect":"%s"}}]}`, vpn.Addr())))
	if e != nil {
		t.Fatal(e)
	}
	defer tunnel.Stop()
	set := func(v int64, on bool, ips ...string) {
		data, _ := json.Marshal(policy.Snapshot{Version: v, Enabled: on, Domains: []string{"example.com"}, IPs: append([]string{}, ips...)})
		if !tunnel.PrepareRules(data) || !tunnel.CommitRules(v) {
			t.Fatal(v)
		}
	}
	request := func(host, want, why string) {
		t.Helper()
		local, peer := net.Pipe()
		defer peer.Close()
		peer.SetDeadline(time.Now().Add(3 * time.Second))
		id := stack.TransportEndpointID{LocalAddress: tcpip.AddrFrom4([4]byte{127, 0, 0, 1}), LocalPort: uint16(plain.Addr().(*net.TCPAddr).Port)}
		go tunnel.relay(local, id, false)
		if host != "" {
			host = "Host: " + host + "\r\n"
		}
		if _, e := io.WriteString(peer, "GET / HTTP/1.0\r\n"+host+"\r\n"); e != nil {
			t.Fatal(e)
		}
		got, _ := bufio.NewReader(peer).ReadString('\n')
		var status struct {
			Version int64
			Events  []decision
		}
		json.Unmarshal(tunnel.RouteStatus(), &status)
		if len(status.Events) == 0 || status.Events[0].Reason != why || strings.TrimSpace(got) != want {
			t.Fatalf("%q want %q status %s", got, want, tunnel.RouteStatus())
		}
		t.Logf("v%d %s => %s, received %q", status.Version, why, status.Events[0].Route, strings.TrimSpace(got))
	}
	set(1, false)
	request("other-example.com", "vpn", "all")
	prior := tunnel.generation()
	set(2, true)
	if prior.ctx.Err() != context.Canceled {
		t.Fatal("stale connections")
	}
	request("api.example.com", "vpn", "domain")
	request("other-example.com", "direct", "default")
	if tunnel.PrepareRules([]byte(`{"enabled":true,"version":3,"ips":["bad"],"domains":[]}`)) || tunnel.CommitRules(3) {
		t.Fatal("invalid update")
	}
	request("other-example.com", "direct", "default")
	set(3, true, "127.0.0.1")
	request("", "vpn", "ip")
	vpn.Close()
	request("", "", "ip")
	set(4, true)
	request("example.com", "", "domain")
	request("example.com.test", "direct", "default")
}

func TestRoutingUDP(t *testing.T) {
	open := func(label string) *net.UDPConn {
		s, e := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
		if e != nil {
			t.Fatal(e)
		}
		t.Cleanup(func() { s.Close() })
		go func() {
			b := make([]byte, 128)
			for {
				_, a, e := s.ReadFrom(b)
				if e != nil {
					return
				}
				s.WriteTo([]byte(label), a)
			}
		}()
		return s
	}
	plain, vpn := open("direct"), open("vpn")
	tunnel, e := Start([]byte(fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"freedom","settings":{"redirect":"%s"}}]}`, vpn.LocalAddr())))
	if e != nil {
		t.Fatal(e)
	}
	defer tunnel.Stop()
	for i, want := range []string{"direct", "vpn"} {
		ips := []string{}
		target := [4]byte{127, 0, 0, 1}
		if i == 1 {
			target = [4]byte{192, 0, 2, 1}
			ips = append(ips, netip.AddrFrom4(target).String())
		}
		v := int64(i + 1)
		data, _ := json.Marshal(policy.Snapshot{Version: v, Enabled: true, Domains: []string{"example.com"}, IPs: ips})
		if !tunnel.PrepareRules(data) || !tunnel.CommitRules(v) {
			t.Fatal(v)
		}
		local, peer := net.Pipe()
		peer.SetDeadline(time.Now().Add(2 * time.Second))
		go tunnel.relay(local, stack.TransportEndpointID{LocalAddress: tcpip.AddrFrom4(target), LocalPort: uint16(plain.LocalAddr().(*net.UDPAddr).Port)}, true)
		peer.Write([]byte("test"))
		b := make([]byte, 12)
		n, err := peer.Read(b)
		peer.Close()
		if err != nil || string(b[:n]) != want || tunnel.HasReply() != (want == "vpn") {
			t.Fatalf("udp %s %v %s", b[:n], err, tunnel.RouteStatus())
		}
	}
}

// Reuse a single resolver socket. The two test responders set different
// recursion-available bits to identify the destination independently of events.
func TestDNSPerQuestion(t *testing.T) {
	open := func(vpn bool) *net.UDPConn {
		s, e := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4(127, 0, 0, 1)})
		if e != nil {
			t.Fatal(e)
		}
		t.Cleanup(func() { s.Close() })
		go func() {
			b := make([]byte, 1024)
			for {
				n, a, e := s.ReadFrom(b)
				if e != nil {
					return
				}
				b[2] |= 128
				if vpn {
					b[3] |= 128
				}
				s.WriteTo(b[:n], a)
			}
		}()
		return s
	}
	plain, vpn := open(false), open(true)
	tunnel, e := Start([]byte(fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"freedom","settings":{"redirect":"%s"}}]}`, vpn.LocalAddr())))
	if e != nil {
		t.Fatal(e)
	}
	defer tunnel.Stop()
	if !tunnel.PrepareRules([]byte(`{"domains":["example.com"],"ips":[],"version":1,"enabled":true}`)) || !tunnel.CommitRules(1) {
		t.Fatal("setup")
	}
	local, peer := net.Pipe()
	defer local.Close()
	defer peer.Close()
	peer.SetDeadline(time.Now().Add(4 * time.Second))
	go tunnel.relayDNS(tunnel.generation(), local, netip.MustParseAddr("127.0.0.1"), uint16(plain.LocalAddr().(*net.UDPAddr).Port), true)
	for i, name := range []string{"example.com.", "other-example.com.", "api.example.com."} {
		m := dnsmessage.Message{Header: dnsmessage.Header{ID: uint16(i)}, Questions: []dnsmessage.Question{{Name: dnsmessage.MustNewName(name), Class: dnsmessage.ClassINET, Type: dnsmessage.TypeAAAA}}}
		data, e := m.Pack()
		if e != nil {
			t.Fatal(e)
		}
		if _, e = peer.Write(data); e != nil {
			t.Fatal(e)
		}
		b := make([]byte, 1024)
		n, e := peer.Read(b)
		var response dnsmessage.Message
		if e != nil || response.Unpack(b[:n]) != nil || response.RecursionAvailable != (i != 1) {
			t.Fatalf("DNS question %d: %v %s", i, e, tunnel.RouteStatus())
		}
	}
}

func TestIPv6DirectAndIP(t *testing.T) {
	plain, e := net.ListenUDP("udp6", &net.UDPAddr{IP: net.IPv6loopback})
	if e != nil {
		t.Skip("IPv6 loopback unavailable")
	}
	defer plain.Close()
	go func() {
		b := make([]byte, 12)
		_, a, e := plain.ReadFrom(b)
		if e == nil {
			plain.WriteTo([]byte("v6"), a)
		}
	}()
	tunnel, e := Start([]byte(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"freedom","settings":{"redirect":"127.0.0.1:0"}}]}`))
	if e != nil {
		t.Fatal(e)
	}
	defer tunnel.Stop()
	if !tunnel.PrepareRules([]byte(`{"domains":[],"ips":["2001:db8::/32"],"version":1,"enabled":true}`)) || !tunnel.CommitRules(1) {
		t.Fatal("setup")
	}
	r := tunnel.generation().Rules
	if d := choose(r, netip.MustParseAddr("2001:db8::1"), "", "UDP"); d.Route != "vpn" || d.Reason != "ip" {
		t.Fatal(d)
	}
	local, peer := net.Pipe()
	defer peer.Close()
	peer.SetDeadline(time.Now().Add(2 * time.Second))
	go tunnel.relay(local, stack.TransportEndpointID{LocalAddress: tcpip.AddrFrom16(netip.IPv6Loopback().As16()), LocalPort: uint16(plain.LocalAddr().(*net.UDPAddr).Port)}, true)
	peer.Write([]byte("test"))
	b := make([]byte, 12)
	n, err := peer.Read(b)
	if err != nil || string(b[:n]) != "v6" {
		t.Fatalf("ipv6 %v %s", err, tunnel.RouteStatus())
	}
}

// The IPv4/IPv6 address of Nova's virtual resolver is not necessarily
// reachable from a cellular network. Only unmatched queries use network DNS.
func TestMobileDNSSelection(t *testing.T) {
	mobile := netip.MustParseAddr("192.0.2.53")
	excluded := netip.MustParseAddr("192.0.2.54")
	custom := netip.MustParseAddr("2001:db8::53")
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	tunnel := &Tunnel{ctx: ctx, networkDNS: []netip.Addr{mobile, excluded, mobile}}
	if !tunnel.PrepareRules([]byte(`{"version":1,"enabled":true,"domains":["example.com"],"ips":["192.0.2.54"]}`)) || !tunnel.CommitRules(1) {
		t.Fatal("setup")
	}
	g := tunnel.generation()
	for _, resolver := range []netip.Addr{novaDNS4, novaDNS6, custom, excluded} {
		for _, domain := range []string{"shop.example.net", "market.example.org", "chat.example.net", "api.example.com"} {
			d := choose(g.Rules, resolver, domain, "DNS/UDP")
			servers := tunnel.dnsServers(g, resolver, 53, d)
			if domain == "api.example.com" || resolver == excluded {
				if d.Route != "vpn" || len(servers) != 1 || servers[0] != resolver {
					t.Fatal("downgrade")
				}
			} else if resolver == custom {
				if len(servers) != 1 || servers[0] != custom {
					t.Fatal("custom DNS redirected")
				}
			} else if len(servers) != 2 || servers[0] != mobile || servers[1] != resolver || d.Route != "direct" {
				t.Fatal("mobile resolver not preferred")
			}
		}
	}
}

// Validate the reply, not just the presence of a UDP datagram.
func TestMobileDNSResponse(t *testing.T) {
	q := dnsmessage.Question{Name: dnsmessage.MustNewName("example.com."), Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}
	m := dnsmessage.Message{Header: dnsmessage.Header{ID: 91, Response: true}, Questions: []dnsmessage.Question{q}}
	check := func(want bool) {
		t.Helper()
		wire, e := m.Pack()
		if e != nil {
			t.Fatal(e)
		}
		frame := append([]byte{byte(len(wire) >> 8), byte(len(wire))}, wire...)
		if validDNS(wire, true, 91, q) != want || validDNS(frame, false, 91, q) != want {
			t.Fatal("wrong DNS response acceptance")
		}
	}
	check(true)
	m.Header.ID++
	check(false)
	m.Header.ID--
	m.Questions[0].Type = dnsmessage.TypeAAAA
	check(false)
	m.Questions[0] = q
	m.Header.RCode = dnsmessage.RCodeServerFailure
	check(false)
	m.Header.RCode = dnsmessage.RCodeNameError
	check(true)
	m.Header.Response = false
	check(false)
}

// No public DNS traffic in this test. Simulate a silent cellular resolver,
// then an answering resolver and verify the application's original DNS ID.
func TestMobileDNSFailover(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	slow := netip.MustParseAddr("192.0.2.53")
	fast := netip.MustParseAddr("192.0.2.54")
	tunnel := &Tunnel{ctx: ctx, networkDNS: []netip.Addr{slow, fast}}
	tunnel.SetPhysicalInterface(45)
	tunnel.dialDirect = func(ctx context.Context, network string, to netip.AddrPort, index int) (net.Conn, error) {
		if network != "udp" || index != 45 || to.Port() != 53 {
			return nil, net.ErrClosed
		}
		client, server := net.Pipe()
		go func() {
			defer server.Close()
			wire, e := dnsFrame(server, true)
			if e != nil {
				return
			}
			if to.Addr() == slow {
				<-ctx.Done()
				return
			}
			if to.Addr() == fast {
				wire[2] |= 128
				server.Write(wire)
			}
		}()
		return client, nil
	}
	if !tunnel.PrepareRules([]byte(`{"version":1,"enabled":true,"domains":["example.com"],"ips":[]}`)) || !tunnel.CommitRules(1) {
		t.Fatal("setup")
	}
	local, peer := net.Pipe()
	defer peer.Close()
	peer.SetDeadline(time.Now().Add(4 * time.Second))
	go tunnel.relayDNS(tunnel.generation(), local, novaDNS4, 53, true)
	defer local.Close()
	question := dnsmessage.Question{Name: dnsmessage.MustNewName("shop.example.net."), Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}
	m := dnsmessage.Message{Header: dnsmessage.Header{ID: 91}, Questions: []dnsmessage.Question{question}}
	wire, _ := m.Pack()
	if _, e := peer.Write(wire); e != nil {
		t.Fatal(e)
	}
	reply, e := dnsFrame(peer, true)
	if e != nil || !validDNS(reply, true, 91, question) {
		t.Fatalf("did not recover %v %s", e, tunnel.RouteStatus())
	}
	var status struct{ Events []decision }
	json.Unmarshal(tunnel.RouteStatus(), &status)
	if len(status.Events) != 3 || status.Events[0].Failed || status.Events[0].Route != "direct" || !status.Events[1].Failed || !status.Events[0].Bound {
		t.Fatalf("wrong history %s", tunnel.RouteStatus())
	}
}

func TestDirectDNSRetryTCP(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	tunnel := &Tunnel{ctx: ctx}
	tunnel.dialDirect = func(ctx context.Context, network string, to netip.AddrPort, index int) (net.Conn, error) {
		if to != netip.AddrPortFrom(novaDNS4, 53) || network != "tcp" {
			return nil, net.ErrClosed
		}
		client, server := net.Pipe()
		go func() {
			defer server.Close()
			frame, err := dnsFrame(server, false)
			if err != nil {
				return
			}
			frame[4] |= 128
			server.Write(frame)
		}()
		return client, nil
	}
	if !tunnel.PrepareRules([]byte(`{"version":1,"enabled":true,"domains":["example.com"],"ips":[]}`)) || !tunnel.CommitRules(1) {
		t.Fatal("setup")
	}
	local, peer := net.Pipe()
	defer peer.Close()
	defer local.Close()
	peer.SetDeadline(time.Now().Add(3 * time.Second))
	go tunnel.relayDNS(tunnel.generation(), local, novaDNS4, 53, true)
	q := dnsmessage.Question{Name: dnsmessage.MustNewName("example.org."), Type: dnsmessage.TypeAAAA, Class: dnsmessage.ClassINET}
	m := dnsmessage.Message{Header: dnsmessage.Header{ID: 91}, Questions: []dnsmessage.Question{q}}
	wire, _ := m.Pack()
	if _, err := peer.Write(wire); err != nil {
		t.Fatal(err)
	}
	reply, e := dnsFrame(peer, true)
	if e != nil || !validDNS(reply, true, 91, q) {
		t.Fatalf("no response %v", e)
	}
	var status struct{ Events []decision }
	json.Unmarshal(tunnel.RouteStatus(), &status)
	if len(status.Events) != 2 || status.Events[0].Transport != "DNS/TCP" || status.Events[0].Failed || !status.Events[1].Failed || status.Events[1].Transport != "DNS/UDP" {
		t.Fatal(string(tunnel.RouteStatus()))
	}
	for _, d := range status.Events {
		if d.Route != "direct" {
			t.Fatal("DNS leak")
		}
	}
}
