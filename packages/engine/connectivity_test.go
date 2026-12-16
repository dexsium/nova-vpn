package engine

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"fmt"
	"math/big"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"sync/atomic"
	"testing"
	"time"
)

func controlFixture(t *testing.T, tag string, handler http.HandlerFunc) (*Tunnel, *x509.CertPool) {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	leaf := &x509.Certificate{SerialNumber: big.NewInt(2), DNSNames: []string{controlHost, secondControlHost}, NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour), ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}, KeyUsage: x509.KeyUsageDigitalSignature}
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
	srv := httptest.NewUnstartedServer(handler)
	srv.TLS = &tls.Config{Certificates: []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: key}}}
	srv.StartTLS()
	t.Cleanup(srv.Close)
	// The default outbound drops traffic. Only the named Xray handler reaches the TLS server.
	config := fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"blackhole","tag":"drop"},{"protocol":"freedom","tag":%q,"settings":{"redirect":%q}}]}`, tag, srv.Listener.Addr().String())
	tunnel, err := Start([]byte(config))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(tunnel.Stop)
	return tunnel, roots
}

func TestIndependentOutbound(t *testing.T) {
	const tag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"
	var status, hits atomic.Int32
	status.Store(204)
	tunnel, roots := controlFixture(t, tag, func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		if r.Host != controlHost || r.URL.RequestURI() != "/generate_204" || r.Header.Get("Authorization") != "" || r.TLS == nil || r.Method != "GET" {
			t.Error("unexpected control request")
		}
		w.Header().Set("Location", "https://example.invalid/")
		time.Sleep(25 * time.Millisecond)
		w.WriteHeader(int(status.Load()))
	})
	if r := tunnel.checkOutbound(tag[:len(tag)-1]+"D", roots); r.Stage != "selection" || r.HTTPSMS != 0 || hits.Load() != 0 || tunnel.HasReply() {
		t.Fatal(r)
	}
	if r := tunnel.checkOutbound(tag, roots); r.Stage != "ok" || r.Tag != tag || r.HTTPSMS < 25 || hits.Load() != 1 || !tunnel.HasReply() {
		t.Fatal(r)
	}
	tunnel.SetRouteNetwork(2)
	status.Store(302)
	if r := tunnel.checkOutbound(tag, roots); r.Stage != "http" || r.Status != 302 || r.Tag != "" || r.HTTPSMS != 0 || hits.Load() != 2 || tunnel.HasReply() {
		t.Fatal(r)
	}
	if r := tunnel.checkOutbound(tag, x509.NewCertPool()); r.Stage != "site.certificate" || r.Tag != "" || r.HTTPSMS != 0 || hits.Load() != 2 || tunnel.HasReply() {
		t.Fatal(r)
	}
}

func TestReplyPath(t *testing.T) {
	tunnel := &Tunnel{ctx: context.Background()}
	tunnel.SetRouteNetwork(1)
	g := tunnel.generation()
	defer g.cancel()
	ip := netip.AddrFrom4([4]byte{192, 0, 2, 1})
	for _, port := range []uint16{53, 853} {
		if tunnel.flowReplyFlag(g, decision{Route: "vpn", Port: port}, ip) != nil {
			t.Fatal("resolver can confirm reachability")
		}
	}
	d := decision{Route: "vpn", Port: 443}
	if tunnel.flowReplyFlag(g, d, netip.IPv6Loopback()) != nil {
		t.Fatal("local reply can confirm the VPN")
	}
	wifi := tunnel.flowReplyFlag(g, d, ip)
	wifi.Store(true)
	tunnel.RouteJournal(1)
	tunnel.SetRouteNetwork(1)
	if !tunnel.HasReply() {
		t.Fatal("clearing the journal or repeating the path erased confirmation")
	}
	tunnel.SetRouteNetwork(2)
	wifi.Store(true)
	if tunnel.HasReply() {
		t.Fatal("late Wi-Fi result confirmed mobile path")
	}
	mobile := tunnel.replyFlag(g)
	tunnel.SetPhysicalInterface(42)
	mobile.Store(true)
	if tunnel.HasReply() {
		t.Fatal("stale interface confirmed VPN")
	}
	tunnel.SetRouteNetwork(4)
	if tunnel.replyFlag(g) != nil {
		t.Fatal("offline path accepted a reply")
	}
}
