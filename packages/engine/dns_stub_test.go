package engine

import (
	"context"
	"net/netip"
	"testing"
)

func TestVirtualDNSPolicy(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	physical := netip.MustParseAddr("192.0.2.53")
	tunnel := &Tunnel{ctx: ctx, networkDNS: []netip.Addr{physical}}
	if !tunnel.UseVirtualDNS() {
		t.Fatal("setup")
	}
	tunnel.profile = profileRouting{primary: "proxy", dns: true, rules: true}
	for _, ip := range []netip.Addr{virtualDNS4, virtualDNS6} {
		if !tunnel.handlesProfileDNS(ip, 53) || tunnel.handlesProfileDNS(ip, 853) {
			t.Fatal("wrong stub port")
		}
		if _, err := tunnel.connect(ctx, tunnel.generation(), ip, 853, false, &decision{Route: "vpn"}); err == nil {
			t.Fatal("virtual DoT must not reach a public resolver")
		}
	}
	for _, ip := range []netip.Addr{novaDNS4, novaDNS6, physical} {
		if tunnel.handlesProfileDNS(ip, 53) {
			t.Fatal("explicit application DNS changed")
		}
		if tunnel.dnsTarget(ip) != ip {
			t.Fatal("explicit destination changed")
		}
	}
	if tunnel.dnsTarget(virtualDNS4) != novaDNS4 || tunnel.dnsTarget(virtualDNS6) != novaDNS6 {
		t.Fatal("stub escaped to upstream")
	}
	if tunnel.UseVirtualDNS() {
		t.Fatal("resolver cannot change after packet processing")
	}
}

func TestVirtualDNSDirectPolicy(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	physical := netip.MustParseAddr("192.0.2.53")
	tunnel := &Tunnel{ctx: ctx, networkDNS: []netip.Addr{physical, virtualDNS4}}
	if !tunnel.UseVirtualDNS() || !tunnel.PrepareRules([]byte(`{"version":1,"enabled":true,"domains":["via.test"],"ips":[]}`)) || !tunnel.CommitRules(1) {
		t.Fatal("setup")
	}
	g := tunnel.generation()
	for _, pair := range [][2]netip.Addr{{virtualDNS4, novaDNS4}, {virtualDNS6, novaDNS6}} {
		direct := choose(g.Rules, pair[0], "outside.test", "DNS/UDP")
		list := tunnel.dnsServers(g, pair[0], 53, direct)
		if direct.Route != "direct" || len(list) != 2 || list[0] != physical || list[1] != pair[1] {
			t.Fatal("direct DNS must stay direct and use physical resolvers")
		}
		vpn := choose(g.Rules, pair[0], "via.test", "DNS/UDP")
		list = tunnel.dnsServers(g, pair[0], 53, vpn)
		if vpn.Route != "vpn" || len(list) != 1 || list[0] != pair[0] {
			t.Fatal("selected DNS must not fall back to physical resolver")
		}
	}
}
