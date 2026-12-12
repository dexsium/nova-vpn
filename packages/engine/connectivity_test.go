package engine

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"fmt"
	"math/big"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

func TestIndependentOutbound(t *testing.T) {
	const tag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	leaf := &x509.Certificate{SerialNumber: big.NewInt(2), DNSNames: []string{controlHost}, NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour), ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}, KeyUsage: x509.KeyUsageDigitalSignature}
	der, err := x509.CreateCertificate(rand.Reader, leaf, leaf, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	cert, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	roots := x509.NewCertPool()
	roots.AddCert(cert)
	var status, hits atomic.Int32
	status.Store(204)
	srv := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		if r.Host != controlHost || r.URL.RequestURI() != "/generate_204" || r.Header.Get("Authorization") != "" || r.TLS == nil || r.Method != "GET" {
			t.Error("unexpected control request")
		}
		w.Header().Set("Location", "https://example.invalid/")
		time.Sleep(25 * time.Millisecond)
		w.WriteHeader(int(status.Load()))
	}))
	srv.TLS = &tls.Config{Certificates: []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: key}}}
	srv.StartTLS()
	defer srv.Close()
	// The default outbound drops traffic. Only the named Xray handler reaches the TLS server.
	config := fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"blackhole","tag":"drop"},{"protocol":"freedom","tag":%q,"settings":{"redirect":%q}}]}`, tag, srv.Listener.Addr().String())
	tunnel, err := Start([]byte(config))
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Stop()
	if r := tunnel.checkOutbound(tag[:len(tag)-1]+"D", roots); r.Stage != "selection" || r.HTTPSMS != 0 || hits.Load() != 0 {
		t.Fatal(r)
	}
	if r := tunnel.checkOutbound(tag, roots); r.Stage != "ok" || r.Tag != tag || r.HTTPSMS < 25 || hits.Load() != 1 {
		t.Fatal(r)
	}
	status.Store(302)
	if r := tunnel.checkOutbound(tag, roots); r.Stage != "http" || r.Status != 302 || r.Tag != "" || r.HTTPSMS != 0 || hits.Load() != 2 {
		t.Fatal(r)
	}
	if r := tunnel.checkOutbound(tag, x509.NewCertPool()); r.Stage != "site.certificate" || r.Tag != "" || r.HTTPSMS != 0 || hits.Load() != 2 {
		t.Fatal(r)
	}
}
