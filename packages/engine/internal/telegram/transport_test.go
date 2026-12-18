package telegram

import (
	"bufio"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	gotls "crypto/tls"

	xnet "github.com/xtls/xray-core/common/net"
	"io"
	"net"
	"net/http"
	"net/netip"
	"os"
	"strings"
	"testing"
	"time"
)

func TestSignatureBoundToTarget(t *testing.T) {
	c, s := net.Pipe()
	defer c.Close()
	defer s.Close()
	c.SetDeadline(time.Now().Add(2 * time.Second))
	result := make(chan error, 1)
	go func() { _, _, err := Authenticate(s); result <- err }()
	var nonce [32]byte
	if _, err := io.ReadFull(c, nonce[:]); err != nil {
		t.Fatal(err)
	}
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	dst := "149.154.167.99:443"
	record := append(append([]byte{}, pub...), byte(len(dst)))
	record = append(record, dst...)
	if _, err := c.Write(append(record, ed25519.Sign(priv, statement(nonce[:], ""))...)); err != nil {
		t.Fatal(err)
	}
	if err := <-result; err != ErrDenied {
		t.Fatalf("bad signature accepted: %v", err)
	}
}

func TestTelegramFilter(t *testing.T) {
	for _, at := range []string{"127.0.0.1:80", "[::1]:443", "1.1.1.1:443", "169.254.169.254:80", "149.154.160.1:8080", "[::ffff:149.154.167.99]:443", "[2001:b28:f23c::1%en0]:443", "149.154.159.255:443", "91.108.24.1:80"} {
		if Allowed(netip.MustParseAddrPort(at)) {
			t.Fatalf("unexpected target %s", at)
		}
	}
	for _, at := range []string{"91.108.4.1:5222", "149.154.175.255:443", "[2001:b28:f23c::1]:80"} {
		if !Allowed(netip.MustParseAddrPort(at)) {
			t.Fatalf("missing target %s", at)
		}
	}
	if len(prefixes) != 14 {
		t.Fatal("partial route set")
	}
}

func TestStream(t *testing.T) {
	free, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	testPort := uint16(free.Addr().(*net.TCPAddr).Port)
	free.Close()
	ln, err := Listen(testPort, func(c net.Conn) {
		go func() {
			defer c.Close()
			_, target, e := Authenticate(c)
			if e != nil || target != "149.154.167.51:443" {
				return
			}
			Reply(c, OK, Status{Used: 123, Reset: time.Now().Add(time.Hour).Unix()})
			io.Copy(c, c)
		}()
	})
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	port := ln.Addr().(*net.TCPAddr).Port
	c, err := NewClient("localhost|localhost", make([]byte, 32))
	if err != nil {
		t.Fatal(err)
	}
	c.dest = xnet.TCPDestination(xnet.LocalHostIP, xnet.Port(port))
	c.stream = transport()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	conn, err := c.Dial(ctx, netip.MustParseAddrPort("149.154.167.51:443"))
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	in := strings.Repeat("telegram", 1500)
	if _, err = io.WriteString(conn, in); err != nil {
		t.Fatal(err)
	}
	out := make([]byte, len(in))
	if _, err = io.ReadFull(conn, out); err != nil || string(out) != in {
		t.Fatal("corrupt echo", err)
	}
	if c.status.Used != 123 {
		t.Fatal("missing quota")
	}
}

// Explicit opt-in only. No app keys, paid accounts or Telegram messages.
func TestPrivateCDN(t *testing.T) {
	file := os.Getenv("NOVA_TG_SMOKE")
	if file == "" {
		t.Skip("requires owner-approved external test")
	}
	b, err := os.ReadFile(file)
	if err != nil {
		t.Fatal("missing public address file")
	}
	var seed [32]byte
	rand.Read(seed[:])
	c, err := NewClient(strings.TrimSpace(string(b)), seed[:])
	if err != nil {
		t.Fatal("invalid address")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	before, err := c.Query(ctx)
	if err != nil || before.Used != 0 {
		t.Fatal("first challenge/quota", err)
	}
	t.Log("CDN -> origin: authenticated, zero used")
	// The server itself must refuse an unlisted destination even without
	// the client's preflight filter. TEST-NET-1 cannot be an external host.
	if x, e := c.open(ctx, "192.0.2.1:443"); e != ErrDenied {
		if x != nil {
			x.Close()
		}
		t.Fatal("server did not reject non-Telegram target", e)
	}
	t.Log("unlisted IP denied by origin")
	var dst netip.AddrPort
	addresses, _ := net.DefaultResolver.LookupNetIP(ctx, "ip4", "core.telegram.org")
	for _, a := range addresses {
		v := netip.AddrPortFrom(a, 443)
		if Allowed(v) {
			dst = v
			break
		}
	}
	if !dst.IsValid() {
		t.Fatal("no verified target in Telegram list")
	}
	conn, err := c.Dial(ctx, dst)
	if err != nil {
		t.Fatal("telegram dial", err)
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	tc := gotls.Client(conn, &gotls.Config{ServerName: "core.telegram.org", MinVersion: gotls.VersionTLS12})
	if tc.HandshakeContext(ctx) != nil {
		t.Fatal("Telegram TLS did not finish")
	}
	if _, err = io.WriteString(tc, "HEAD /resources/cidr.txt HTTP/1.1\r\nHost: core.telegram.org\r\nConnection: close\r\n\r\n"); err != nil {
		t.Fatal("HEAD write failed")
	}
	r, err := http.ReadResponse(bufio.NewReader(io.LimitReader(tc, 16384)), &http.Request{Method: "HEAD"})
	if err != nil || r.StatusCode != 200 {
		t.Fatal("HEAD failed")
	}
	r.Body.Close()
	conn.Close()
	after, err := c.Query(ctx)
	if err != nil || after.Used < 1 || after.Used > 65536 || after.Reset != before.Reset {
		t.Fatal("quota mismatch", err)
	}
	t.Log("Telegram certificate verified; HTTPS 200; charge", after.Used, "reset", time.Unix(after.Reset, 0).UTC())

}
