// Copied into the isolated engine build only on Android.
package engine

import (
    "crypto/ed25519"
    "encoding/base64"
    "net/netip"
    "strings"
)

func (t *Tunnel) SetResolvers(servers string) {
    var addrs []netip.Addr
    for _, token := range strings.Fields(servers) {
        if a, err := netip.ParseAddr(token); err == nil && a.IsGlobalUnicast() && !a.Is4In6() && len(addrs)<3 {
            addrs = append(addrs, a)
        }
    }
    t.dnsMu.Lock()
    t.networkDNS = addrs
    t.dnsMu.Unlock()
}

func VerifyDirectory(data, signature []byte) bool {
    public, err := base64.StdEncoding.DecodeString("YyHq1vZxmM+eV5cGEyqaBREK10FIoUlm3c2oYZqv3CA=")
    return err == nil && len(data) <= 4096 && ed25519.Verify(public, data, signature)
}
