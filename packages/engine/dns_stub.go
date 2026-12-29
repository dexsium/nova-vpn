package engine

import "net/netip"

var virtualDNS4 = netip.MustParseAddr("198.18.0.1")
var virtualDNS6 = netip.MustParseAddr("fd72:6e6f:7661::1")

// UseVirtualDNS configures Android's local resolver before rules/packet ingress.
// A public resolver as the stub lets Android upgrade to DNS-over-TLS and bypass
// the subscription's DNS handler. The virtual addresses never leave the device;
// ordinary DNS is translated to the existing upstream, with the same route.
// iOS keeps its existing resolver addresses unless this is explicitly called.
func (t *Tunnel) UseVirtualDNS() bool {
	t.routes.Lock()
	defer t.routes.Unlock()
	if t.routes.current != nil || t.ctx.Err() != nil {
		return false
	}
	t.stub4, t.stub6 = virtualDNS4, virtualDNS6
	return true
}

func (t *Tunnel) isDNSStub(ip netip.Addr) bool {
	if t.stub4.IsValid() {
		return ip == t.stub4 || ip == t.stub6
	}
	return ip == novaDNS4 || ip == novaDNS6
}

func (t *Tunnel) dnsTarget(ip netip.Addr) netip.Addr {
	if t.stub4.IsValid() {
		if ip == t.stub4 {
			return novaDNS4
		}
		if ip == t.stub6 {
			return novaDNS6
		}
	}
	return ip
}

func (t *Tunnel) handlesProfileDNS(ip netip.Addr, port uint16) bool {
	return t.profile.dns && port == 53 && t.isDNSStub(ip)
}
