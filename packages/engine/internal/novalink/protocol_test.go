package novalink

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/tls"
	"crypto/x509"
	"io"
	"net"
	"net/http"
	"net/netip"
	"os"
	"sync/atomic"
	"testing"
	"time"

	"github.com/pion/turn/v5"
)

func TestNoPrivateTargets(t *testing.T) {
	for _, s := range []string{"127.0.0.1", "0.1.1.1", "::1", "10.0.0.1", "169.254.169.254", "fe80::1", "::ffff:127.0.0.1", "fd00::1", "100.65.0.1", "192.168.9.9", "192.0.2.1", "64:ff9b::a00:1", "2002:7f00:1::1"} {
		if public(netip.MustParseAddr(s)) {
			t.Fatal(s)
		}
	}
	for _, s := range []string{"1.1.1.1", "2606:4700:4700::1111"} {
		if !public(netip.MustParseAddr(s)) {
			t.Fatal(s)
		}
	}
}

func TestTURNEndToEnd(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	must := func(e error) {
		t.Helper()
		if e != nil {
			t.Fatal(e)
		}
	}
	gateway, e := Generate()
	must(e)
	relay, e := generate([]net.IP{net.ParseIP("127.0.0.1")})
	must(e)
	cert, e := x509.ParseCertificate(relay.Certificate)
	must(e)
	roots := x509.NewCertPool()
	roots.AddCert(cert)
	// TLS TURN and the QUIC gateway have independent keys and listeners.
	l, e := tls.Listen("tcp4", "127.0.0.1:0", &tls.Config{Certificates: []tls.Certificate{{Certificate: [][]byte{relay.Certificate}, PrivateKey: ed25519.PrivateKey(relay.Private)}}, MinVersion: tls.VersionTLS12})
	must(e)
	defer l.Close()
	var allocations atomic.Int32
	server, e := turn.NewServer(turn.ServerConfig{Realm: "nova.test", AuthHandler: func(r *turn.RequestAttributes) (string, []byte, bool) {
		allocations.Add(1)
		return r.Username, turn.GenerateAuthKey(r.Username, "nova.test", "test-only"), r.Username == "device"
	}, ListenerConfigs: []turn.ListenerConfig{{Listener: l, RelayAddressGenerator: &turn.RelayAddressGeneratorStatic{RelayAddress: net.ParseIP("127.0.0.1"), Address: "127.0.0.1"}}}})
	must(e)
	defer server.Close()
	if stage := ProbeRelay(l.Addr().String(), roots); stage != "ok" || allocations.Load() != 0 {
		t.Fatal("relay preflight", stage)
	}
	udp, e := net.ListenPacket("udp4", "127.0.0.1:0")
	must(e)
	defer udp.Close()
	go func() {
		buf := make([]byte, 65535)
		for {
			n, src, err := udp.ReadFrom(buf)
			if err != nil {
				return
			}
			udp.WriteTo(buf[:n], src)
		}
	}()
	tcp, e := net.Listen("tcp4", "127.0.0.1:0")
	must(e)
	defer tcp.Close()
	go func() {
		for {
			c, err := tcp.Accept()
			if err != nil {
				return
			}
			go func() { defer c.Close(); io.Copy(c, c) }()
		}
	}()
	socket, e := net.ListenPacket("udp4", "127.0.0.1:0")
	must(e)
	defer socket.Close()
	go func() {
		serve(ctx, socket, gateway, func(ctx context.Context, n, a string) (net.Conn, error) {
			if os.Getenv("NOVA_TEST_HTTPS") == "1" && n == "tcp" && a == "cp.cloudflare.com:443" {
				return dialPublic(ctx, n, a)
			}
			if a != udp.LocalAddr().String() && a != tcp.Addr().String() {
				return nil, errDenied
			}
			return new(net.Dialer).DialContext(ctx, n, a)
		})
	}()
	cfg := Config{Gateway: socket.LocalAddr().String(), Relay: l.Addr().String(), Username: "device", Password: "test-only", Certificate: gateway.Certificate, Key: gateway.Key}
	if _, err := Connect(ctx, cfg); err == nil {
		t.Fatal("untrusted relay accepted")
	}
	bad := cfg
	bad.Key = make([]byte, 32)
	if _, err := connect(ctx, bad, roots); err == nil {
		t.Fatal("bad key accepted")
	}
	bad = cfg
	bad.Certificate = relay.Certificate
	if _, err := connect(ctx, bad, roots); err == nil {
		t.Fatal("wrong gateway accepted")
	}
	c, e := connect(ctx, cfg, roots)
	must(e)
	defer c.Close()
	if allocations.Load() == 0 {
		t.Fatal("TURN not used")
	}
	check := func(network, address string) {
		f, e := c.Dial(ctx, network, address)
		must(e)
		defer f.Close()
		f.SetDeadline(time.Now().Add(4 * time.Second))
		for _, size := range []int{1, 1232, 8000} {
			payload := bytes.Repeat([]byte{77}, size)
			_, e = f.Write(payload)
			must(e)
			got := make([]byte, size)
			if network == "udp" {
				n, e := f.Read(got)
				must(e)
				if n != size {
					t.Fatal(n)
				}
			} else {
				_, e = io.ReadFull(f, got)
				must(e)
			}
			if !bytes.Equal(payload, got) {
				t.Fatal("corrupt payload")
			}
		}
	}
	check("tcp", tcp.Addr().String())
	check("udp", udp.LocalAddr().String())
	if os.Getenv("NOVA_TEST_HTTPS") == "1" {
		tr := &http.Transport{DialContext: c.Dial, DisableKeepAlives: true}
		httpClient := http.Client{Transport: tr, Timeout: 10 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
		start := time.Now()
		r, err := httpClient.Get("https://cp.cloudflare.com/generate_204")
		must(err)
		r.Body.Close()
		if r.StatusCode != 204 || r.TLS == nil || len(r.TLS.VerifiedChains) == 0 {
			t.Fatal("HTTPS not confirmed")
		}
		t.Logf("TURN TLS -> Nova Link QUIC -> HTTPS %d in %v", r.StatusCode, time.Since(start))
	}
	n := allocations.Load()
	c.conn.CloseWithError(0, "test disconnect")
	check("tcp", tcp.Addr().String())
	if allocations.Load() <= n {
		t.Fatal("session was not reopened")
	}
	c.Close()
	if _, e = c.Dial(ctx, "tcp", tcp.Addr().String()); e == nil {
		t.Fatal("connected after stop")
	}
}
