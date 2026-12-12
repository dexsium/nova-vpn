package agentlink

import (
	"context"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"math/big"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestVerifyPinnedAgent(t *testing.T) {
	key, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	leaf := &x509.Certificate{SerialNumber: big.NewInt(1), IPAddresses: []net.IP{net.ParseIP("192.0.2.1")}, NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(time.Hour), ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}, KeyUsage: x509.KeyUsageDigitalSignature}
	der, _ := x509.CreateCertificate(rand.Reader, leaf, leaf, &key.PublicKey, key)
	srv := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/nova-diagnostics/v1/probe" || r.Header.Get("Authorization") != "Bearer "+strings.Repeat("a", 64) {
			w.WriteHeader(401)
			return
		}
		w.Write([]byte("{\"ok\":true}"))
	}))
	srv.TLS = &tls.Config{Certificates: []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: key}}}
	srv.StartTLS()
	defer srv.Close()
	dial := func(ctx context.Context, n, a string) (net.Conn, error) {
		return net.Dial("tcp", srv.Listener.Addr().String())
	}
	check := func(raw []byte) Reply {
		data, _ := json.Marshal(Request{Certificate: raw, IP: "192.0.2.1", Token: strings.Repeat("a", 64), Path: "probe", Verb: "POST"})
		var res Reply
		if e := json.Unmarshal(Do(context.Background(), data, dial), &res); e != nil {
			t.Fatal(e)
		}
		return res
	}
	got := check(der)
	if !got.TLS || !got.FirstByte || got.Status != 200 || got.Stage != "ok" {
		t.Fatalf("failure at %s", got.Stage)
	}
	leaf.SerialNumber = big.NewInt(2)
	other, _ := x509.CreateCertificate(rand.Reader, leaf, leaf, &key.PublicKey, key)
	if bad := check(other); bad.Stage != "tls" || bad.TLS || !bad.TLSStarted || bad.Domain != "x509" || bad.Code != "UnknownAuthority" || bad.Source == "" {
		t.Log(bad)
		t.Fatal("did not reject another certificate")
	}
}
