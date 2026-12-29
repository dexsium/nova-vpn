// Copied only into the emulator engine, never the release ARM64 engine.
package engine

import (
	"crypto/x509"
	"encoding/json"
)

// FixtureCheck uses the normal selected-outbound HTTPS check with the disposable
// local fixture CA. It does not install a CA or change production trust stores.
func (t *Tunnel) FixtureCheck(tag string, pem []byte) []byte {
	roots := x509.NewCertPool()
	if len(pem) > 8192 || !roots.AppendCertsFromPEM(pem) {
		return []byte(`{"Stage":"selection"}`)
	}
	result := t.checkOutbound(tag, roots)
	data, _ := json.Marshal(result)
	return data
}
