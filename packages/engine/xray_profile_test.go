package engine

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/netip"
	"strings"
	"testing"
	"time"

	"github.com/xtls/xray-core/common/session"
	"golang.org/x/net/dns/dnsmessage"
	"nova.local/engine/internal/policy"
)

// Local echo handlers distinguish a provider rule from Nova's forced proxy.
// No network dependency and no client credentials.
func TestXrayProfileRoutingPriority(t *testing.T) {
	proxy := routeListener(t, "primary")
	other := routeListener(t, "provider")
	fixture := fmt.Sprintf(`{
        "log":{"loglevel":"none"},
        "outbounds":[
          {"protocol":"freedom","tag":"nova-00000000-0000-4000-8000-000000000001","settings":{"redirect":"%s"}},
          {"protocol":"freedom","tag":"rule","settings":{"redirect":"%s"}},
          {"protocol":"blackhole","tag":"deny"}],
        "routing":{"domainStrategy":"AsIs","rules":[{"type":"field","domain":["full:via.test"],"inboundTag":["nova-packets"],"outboundTag":"rule"}]}
    }`, proxy.Addr(), other.Addr())
	tunnel, err := Start([]byte(fixture))
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Stop()
	request := func(host, want string) {
		t.Helper()
		g := tunnel.generation()
		ip := netip.MustParseAddr("192.0.2.3")
		d := choose(g.Rules, ip, host, "TCP")
		if d.Route != "vpn" {
			t.Fatal("expected proxy decision")
		}
		if !g.Enabled && tunnel.flowReplyFlag(g, d, ip) != nil {
			t.Fatal("a direct provider rule could falsely confirm proxy connectivity")
		}
		c, e := tunnel.connect(g.ctx, g, ip, 80, false, &d)
		if e != nil {
			t.Fatal(e)
		}
		defer c.Close()
		_ = c.SetDeadline(time.Now().Add(4 * time.Second))
		if _, err := io.WriteString(c, "GET / HTTP/1.1\r\nHost: "+host+"\r\n\r\n"); err != nil {
			t.Fatal(err)
		}
		got, err := bufio.NewReader(c).ReadString('\n')
		if err != nil || strings.TrimSpace(got) != want {
			t.Fatalf("received %q (err %v), want %s", got, err, want)
		}
	}
	set := func(version int64, on bool) {
		payload, _ := json.Marshal(policy.Snapshot{Version: version, Enabled: on, Domains: []string{"via.test"}, IPs: []string{}})
		if !tunnel.PrepareRules(payload) || !tunnel.CommitRules(version) {
			t.Fatal("switch failed")
		}
	}
	request("via.test", "provider")
	request("different.test", "primary")
	set(1, true)
	request("via.test", "primary")
	set(2, false)
	request("via.test", "provider")
}

// Exercise the native Xray loader for the three supported profile shapes.
// Starting a client without dialing does not contact the test addresses.
func TestXrayProfileTransports(t *testing.T) {
	const peer = `"protocol":"vless","settings":{"vnext":[{"address":"edge.test","port":443,"users":[{"id":"00000000-0000-4000-8000-000000000001","encryption":"none"}]}]}`
	for name, outbound := range map[string]string{
		"reality":   peer + `,"streamSettings":{"network":"tcp","security":"reality","tcpSettings":{"header":{"type":"none"}},"realitySettings":{"fingerprint":"chrome","serverName":"target.test","publicKey":"AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE","shortId":"0123","spiderX":"/"}}`,
		"websocket": peer + `,"mux":{"enabled":false},"streamSettings":{"network":"ws","security":"tls","tlsSettings":{"serverName":"target.test","alpn":["http/1.1"]},"wsSettings":{"host":"target.test","path":"/sample"},"finalmask":{"tcp":[]}}`,
		"hysteria":  `"protocol":"hysteria","settings":{"version":2,"address":"hy.test","port":443},"streamSettings":{"network":"hysteria","security":"tls","tlsSettings":{"serverName":"hy.test"},"hysteriaSettings":{"version":2,"auth":"fixture-auth"}}`,
	} {
		t.Run(name, func(t *testing.T) {
			const tag = "nova-00000000-0000-4000-8000-000000000001"
			input := fmt.Sprintf(`{"log":{"loglevel":"none"},"dns":{"servers":["127.0.0.1"],"queryStrategy":"UseIPv4"},
                "outbounds":[{"tag":%q,%s},{"protocol":"freedom","tag":"direct"},{"protocol":"blackhole","tag":"deny"},
                    {"protocol":"dns","tag":"nova-profile-dns","settings":{"nonIPQuery":"reject"}}],
                "routing":{"domainStrategy":"AsIs","rules":[
                    {"type":"field","domain":["full:direct.test"],"outboundTag":"direct"},
                    {"type":"field","port":"25","outboundTag":"deny"},
                    {"type":"field","network":"tcp,udp","outboundTag":%q}]}}`, tag, outbound, tag)
			tunnel, err := Start([]byte(input))
			if err != nil {
				t.Fatal(err)
			}
			defer tunnel.Stop()
			if !tunnel.hasOutbound(tag) || tunnel.profile.primary != tag {
				t.Fatal("primary proxy unavailable")
			}
		})
	}
}

func TestXrayProfileDNSPriority(t *testing.T) {
	profile := profileRouting{primary: "proxy", rules: true, dns: true}
	tag := func(ip netip.Addr, port uint16, whitelist bool) string {
		return session.GetForcedOutboundTagFromContext(profile.context(context.Background(), whitelist, ip, port))
	}
	for _, ip := range []netip.Addr{novaDNS4, novaDNS6} {
		if tag(ip, 53, false) != "nova-profile-dns" || tag(ip, 53, true) != "proxy" {
			t.Fatal("wrong DNS policy priority")
		}
		if tag(ip, 443, false) != "" {
			t.Fatal("non-DNS request redirected")
		}
	}
	if tag(netip.MustParseAddr("192.0.2.53"), 53, false) != "" {
		t.Fatal("explicit application DNS destination redirected")
	}
}

func TestXrayProfileResolver(t *testing.T) {
	for _, virtual := range []bool{false, true} {
		t.Run(fmt.Sprint("virtual=", virtual), func(t *testing.T) { testProfileResolver(t, virtual) })
	}
}

func testProfileResolver(t *testing.T, virtual bool) {
	config := `{
        "log":{"loglevel":"none"},
        "dns":{"hosts":{"full:static.test":"192.0.2.55"},"servers":["127.0.0.1"]},
        "outbounds":[
           {"tag":"nova-00000000-0000-4000-8000-000000000001","protocol":"blackhole"},
           {"tag":"nova-profile-dns","protocol":"dns","settings":{"nonIPQuery":"reject"}}
        ]
    }`
	tunnel, err := Start([]byte(config))
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Stop()
	resolver := novaDNS4
	if virtual {
		if !tunnel.UseVirtualDNS() {
			t.Fatal("virtual resolver setup")
		}
		resolver = virtualDNS4
	}
	g := tunnel.generation()
	d := choose(g.Rules, resolver, "static.test", "DNS/UDP")
	c, err := tunnel.connect(g.ctx, g, resolver, 53, true, &d)
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	msg := dnsmessage.Message{Header: dnsmessage.Header{ID: 17, RecursionDesired: true}, Questions: []dnsmessage.Question{{Name: dnsmessage.MustNewName("static.test."), Class: dnsmessage.ClassINET, Type: dnsmessage.TypeA}}}
	payload, err := msg.Pack()
	if err != nil {
		t.Fatal(err)
	}
	if _, err = c.Write(payload); err != nil {
		t.Fatal(err)
	}
	data := make([]byte, 2048)
	expire := time.AfterFunc(3*time.Second, func() { _ = c.Close() })
	defer expire.Stop()
	n, err := c.Read(data)
	if err != nil {
		t.Fatal(err)
	}
	var response dnsmessage.Message
	if err = response.Unpack(data[:n]); err != nil || response.ID != 17 || len(response.Answers) != 1 {
		t.Fatalf("resolver did not answer: %v", err)
	}
	answer, ok := response.Answers[0].Body.(*dnsmessage.AResource)
	if !ok || answer.A != [4]byte{192, 0, 2, 55} {
		t.Fatal("wrong DNS response")
	}
}
