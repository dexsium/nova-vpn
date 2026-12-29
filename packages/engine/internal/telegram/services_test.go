package telegram

import (
	"bufio"
	"context"
	"crypto/tls"
	"io"
	"net"
	"net/http"
	"net/netip"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestServiceBoundary(t *testing.T) {
	s := Services{"profile.example.test", "pay.example.test"}
	if !s.Valid() {
		t.Fatal("valid policy rejected")
	}
	for _, h := range []string{"profile.example.test", "cdn.pay.example.test"} {
		if !s.Allows(h) {
			t.Fatal(h)
		}
	}
	for _, h := range []string{"bank.example.test", "profile.example.test.evil.test", "evilprofile.example.test", "127.0.0.1", "Profile.example.test", "profile.example.test."} {
		if s.Allows(h) {
			t.Fatal("escaped root", h)
		}
	}
	for _, s := range []Services{{"*"}, {"test"}, {"127.0.0.1"}, {"-bad.example.test"}, {"good.test", "good.test"}} {
		if s.Valid() {
			t.Fatal("invalid policy accepted")
		}
	}
}
func TestServicePublicResolution(t *testing.T) {
	dialed := false
	dial := func(context.Context, string, string) (net.Conn, error) { dialed = true; return nil, ErrService }
	for _, ip := range []string{"127.0.0.1", "::1", "::ffff:127.0.0.1", "10.0.0.1", "169.254.169.254", "100.64.0.1", "198.18.0.1", "2001:db8::1", "64:ff9b::a00:1", "fc00::1", "fe80::1"} {
		lookup := func(context.Context, string) ([]netip.Addr, error) {
			return []netip.Addr{netip.MustParseAddr("1.1.1.1"), netip.MustParseAddr(ip)}, nil
		}
		if _, e := PublicHTTPS(context.Background(), "pay.example.test", lookup, dial); e != ErrDenied || dialed {
			t.Fatal("nonpublic answer escaped", ip, e)
		}
	}
}
func TestServiceClientHello(t *testing.T) {
	for _, matching := range []bool{false, true} {
		left, right := net.Pipe()
		left.SetDeadline(time.Now().Add(time.Second))
		right.SetDeadline(time.Now().Add(time.Second))
		go func() {
			client := tls.Client(left, &tls.Config{ServerName: "pay.example.test", MinVersion: tls.VersionTLS12})
			client.Handshake()
			left.Close()
		}()
		host := "other.example.test"
		if matching {
			host = "pay.example.test"
		}
		data, e := ClientHello(right, host)
		right.Close()
		if matching && (e != nil || len(data) == 0) {
			t.Fatal("valid hello", e)
		}
		if !matching && e == nil {
			t.Fatal("name mismatch accepted")
		}
	}
}
func TestProxyBankUsesOnlyPhysicalDial(t *testing.T) {
	var relayed, direct atomic.Int32
	makeDial := func(counter *atomic.Int32) func(context.Context, string, string) (net.Conn, error) {
		return func(ctx context.Context, network, address string) (net.Conn, error) {
			counter.Add(1)
			a, b := net.Pipe()
			go func() { defer b.Close(); buf := make([]byte, 4); io.ReadFull(b, buf); b.Write([]byte("PONG")) }()
			return a, nil
		}
	}
	p, e := StartProxy(context.Background(), Services{"pay.example.test"}, makeDial(&relayed), makeDial(&direct))
	if e != nil {
		t.Fatal(e)
	}
	defer p.Close()
	for _, host := range []string{"pay.example.test", "bank.example.test"} {
		c, e := net.Dial("tcp", p.listener.Addr().String())
		if e != nil {
			t.Fatal(e)
		}
		c.SetDeadline(time.Now().Add(time.Second))
		io.WriteString(c, "CONNECT "+host+":443 HTTP/1.1\r\nHost: "+host+":443\r\n\r\n")
		r := bufio.NewReader(c)
		res, e := http.ReadResponse(r, &http.Request{Method: "CONNECT"})
		if e != nil || res.StatusCode != 200 {
			t.Fatal("CONNECT failed", e)
		}
		io.WriteString(c, "PING")
		answer := make([]byte, 4)
		_, e = io.ReadFull(r, answer)
		c.Close()
		if e != nil || string(answer) != "PONG" {
			t.Fatal("stream broken", e)
		}
	}
	if relayed.Load() != 1 || direct.Load() != 1 {
		t.Fatal("bank left through remote relay")
	}
}
func TestProxyPlainHTTPAlwaysDirect(t *testing.T) {
	var relayed atomic.Int32
	direct := func(ctx context.Context, n, a string) (net.Conn, error) {
		c, s := net.Pipe()
		go func() {
			defer s.Close()
			r := bufio.NewReader(s)
			req, e := http.ReadRequest(r)
			if e == nil {
				req.Body.Close()
				io.WriteString(s, "HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\ndirect")
			}
		}()
		return c, nil
	}
	p, e := StartProxy(context.Background(), Services{"pay.example.test"}, func(context.Context, string, string) (net.Conn, error) { relayed.Add(1); return nil, ErrDenied }, direct)
	if e != nil {
		t.Fatal(e)
	}
	defer p.Close()
	c, _ := net.Dial("tcp", p.listener.Addr().String())
	defer c.Close()
	c.SetDeadline(time.Now().Add(time.Second))
	io.WriteString(c, "GET http://bank.example.test/ HTTP/1.1\r\nHost: bank.example.test\r\nConnection: close\r\n\r\n")
	res, e := http.ReadResponse(bufio.NewReader(c), nil)
	if e != nil {
		t.Fatal(e)
	}
	body, _ := io.ReadAll(res.Body)
	res.Body.Close()
	if strings.TrimSpace(string(body)) != "direct" || relayed.Load() != 0 {
		t.Fatal("HTTP unexpectedly relayed")
	}
}
