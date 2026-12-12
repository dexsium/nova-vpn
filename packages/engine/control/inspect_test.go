package control

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"io"
	"log"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func fixture(t *testing.T, expired bool, handler http.HandlerFunc) (inspection, *x509.CertPool, chan string) {
	t.Helper()
	now := time.Now()
	cert := &x509.Certificate{SerialNumber: big.NewInt(9), DNSNames: []string{"test.example"}, NotBefore: now.Add(-time.Hour), NotAfter: now.Add(time.Hour), KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}}
	if expired {
		cert.NotAfter = now.Add(-time.Minute)
	}
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	der, err := x509.CreateCertificate(rand.Reader, cert, cert, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	leaf, err := x509.ParseCertificate(der)
	if err != nil {
		t.Fatal(err)
	}
	roots := x509.NewCertPool()
	roots.AddCert(leaf)
	srv := httptest.NewUnstartedServer(handler)
	srv.Config.ErrorLog = log.New(io.Discard, "", 0)
	names := make(chan string, 10)
	srv.TLS = &tls.Config{Certificates: []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: key}}, GetConfigForClient: func(hello *tls.ClientHelloInfo) (*tls.Config, error) { names <- hello.ServerName; return nil, nil }}
	srv.StartTLS()
	t.Cleanup(srv.Close)
	addr := srv.Listener.Addr().(*net.TCPAddr)
	return inspection{Host: addr.IP.String(), Port: addr.Port, SNI: "test.example", Mode: "tls"}, roots, names
}

func TestInspectionCertificate(t *testing.T) {
	for _, test := range []struct {
		name, want     string
		expired, trust bool
	}{
		{"test.example", "ok", false, true},
		{"other.example", "mismatch", false, true},
		{"test.example", "expired", true, true},
		{"test.example", "untrusted", false, false},
	} {
		t.Run(test.want, func(t *testing.T) {
			q, roots, names := fixture(t, test.expired, func(http.ResponseWriter, *http.Request) { t.Error("unexpected HTTP") })
			q.SNI = test.name
			if !test.trust {
				roots = x509.NewCertPool()
			}
			r := measure(t.Context(), q, roots)
			if r.Code != test.want || r.Matches == nil || *r.Matches != (test.name == "test.example") || r.TLS == nil || r.TCP == nil || r.After == 0 || r.Before == 0 || r.DNS != nil {
				t.Fatalf("%+v", r)
			}
			if test.want == "ok" && !strings.HasPrefix(r.Version, "TLS 1.") {
				t.Fatal(r.Version)
			}
			if len(names) != 1 || <-names != q.SNI {
				t.Fatal("incorrect ClientHello")
			}
		})
	}
}

func TestInspectionHTTP(t *testing.T) {
	q, roots, _ := fixture(t, false, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.String() != "/" || !strings.HasPrefix(r.Host, "test.example:") || r.Header.Get("Authorization") != "" || r.Header.Get("Cookie") != "" {
			t.Error("unexpected request")
		}
		if r.Method == "HEAD" {
			http.Redirect(w, r, "/other", 302)
			return
		}
		io.WriteString(w, strings.Repeat("x", 300000))
	})
	q.Mode = "https"
	r := measure(t.Context(), q, roots)
	if r.Code != "ok" || r.Status != 302 || r.HTTP == nil || r.Bytes != 0 {
		t.Fatal(r)
	}
	q.Mode = "sample"
	r = measure(t.Context(), q, roots)
	if r.Code != "ok" || r.Bytes != 256<<10 || r.Transfer == nil || r.Status != 200 {
		t.Fatal(r)
	}
	plain := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(403) }))
	defer plain.Close()
	addr := plain.Listener.Addr().(*net.TCPAddr)
	q = inspection{Host: addr.IP.String(), Port: addr.Port, Mode: "http"}
	r = measure(t.Context(), q, nil)
	if r.Status != 403 || r.Code != "ok" || r.TLS != nil {
		t.Fatal(r)
	}
	q.Mode = "tcp"
	if r = measure(t.Context(), q, nil); r.Code != "ok" || r.HTTP != nil {
		t.Fatal(r)
	}
	plain.Close()
	if r = measure(t.Context(), q, nil); r.Stage != "tcp" || r.Code == "ok" {
		t.Fatal(r)
	}
}

func TestInspectionBridge(t *testing.T) {
	if !BeginInspection() || BeginInspection() {
		t.Fatal("reservation")
	}
	StopInspection()
	var r measurement
	in := []byte("{\"mode\":\"dns\",\"port\":443,\"host\":\"localhost\"}")
	if json.Unmarshal(Inspect(in), &r) != nil || r.Code != "cancelled" {
		t.Fatal(r)
	}
	if !BeginInspection() || json.Unmarshal(Inspect(in), &r) != nil || r.Code != "ok" || len(r.Addresses) == 0 {
		t.Fatal(r)
	}
	conn, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	q := inspection{Host: "127.0.0.1", Port: conn.Addr().(*net.TCPAddr).Port, Mode: "tls", SNI: "test.example"}
	result := make(chan measurement, 1)
	go func() { result <- measure(ctx, q, nil) }()
	client, err := conn.Accept()
	if err != nil {
		t.Fatal(err)
	}
	defer client.Close()
	cancel()
	select {
	case m := <-result:
		if m.Code != "cancelled" {
			t.Fatal(m)
		}
	case <-time.After(time.Second):
		t.Fatal("cancellation timed out")
	}
}

func TestInspectionInput(t *testing.T) {
	for _, s := range []string{"", "*.example", "https://example.com", "user@example.com", "a..b", "127.0.0.1", "::1", "host:443", "a\r\nfoo", "-bad", "bad-", "a/secret"} {
		if domain(s) {
			t.Error(s)
		}
	}
	for _, p := range []int{-1, 0, 65536} {
		if (inspection{Host: "localhost", Port: p, Mode: "tcp"}).valid() {
			t.Error(p)
		}
	}
}
