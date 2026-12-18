package telegram

import (
	"net/netip"
	"strings"
)

// Source: https://core.telegram.org/resources/cidr.txt
// Both the iOS split routes and the server's final dial guard use this list.
// Do not accept DNS names or domains supplied by a client.
const networks = `91.108.56.0/22
91.108.4.0/22
91.108.8.0/22
91.108.16.0/22
91.108.12.0/22
149.154.160.0/20
91.105.192.0/23
91.108.20.0/22
185.76.151.0/24
2001:b28:f23d::/48
2001:b28:f23f::/48
2001:67c:4e8::/48
2001:b28:f23c::/48
2a0a:f280::/32`

var prefixes = func() []netip.Prefix {
	var result []netip.Prefix
	for _, cidr := range strings.Fields(networks) {
		result = append(result, netip.MustParsePrefix(cidr))
	}
	return result
}()

func Routes() string { return networks }

func Allowed(to netip.AddrPort) bool {
	ip := to.Addr()
	if !ip.IsValid() || ip.Is4In6() || ip.Zone() != "" {
		return false
	}
	switch to.Port() {
	case 80, 443, 5222:
	default:
		return false
	}
	for _, network := range prefixes {
		if network.Contains(ip) {
			return true
		}
	}
	return false
}
