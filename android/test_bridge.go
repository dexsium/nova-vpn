// Copied only into the emulator engine, never the release ARM64 engine.
package engine

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/session"
	"github.com/xtls/xray-core/core"
	"net"
	"net/http"
	"net/http/httptrace"
	"time"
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

func (t *Tunnel) FixtureDebug(tag string, pem []byte) string {
	roots := x509.NewCertPool()
	if !roots.AppendCertsFromPEM(pem) {
		return "fixture root rejected"
	}
	ctx, cancel := context.WithTimeout(t.ctx, 5*time.Second)
	defer cancel()
	negotiated := ""
	tr := &http.Transport{DisableKeepAlives: true, TLSClientConfig: &tls.Config{RootCAs: roots, ServerName: controlHost, MinVersion: tls.VersionTLS12}, DialContext: func(_ context.Context, _, _ string) (net.Conn, error) {
		return core.Dial(session.SetForcedOutboundTagToContext(ctx, tag), t.core, xnet.TCPDestination(xnet.DomainAddress(controlHost), 443))
	}}
	defer tr.CloseIdleConnections()
	trace := &httptrace.ClientTrace{TLSHandshakeDone: func(s tls.ConnectionState, e error) { negotiated = s.NegotiatedProtocol }}
	req, _ := http.NewRequestWithContext(httptrace.WithClientTrace(ctx, trace), "GET", "https://"+controlHost+"/generate_204", nil)
	resp, err := (&http.Client{Transport: tr}).Do(req)
	if err != nil {
		return "ALPN=" + negotiated + "; fixture-only HTTP error: " + err.Error()
	}
	defer resp.Body.Close()
	return "ALPN=" + negotiated + "; " + resp.Status
}
