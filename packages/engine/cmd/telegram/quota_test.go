package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/binary"
	"io"
	"net"
	tg "nova.local/engine/internal/telegram"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestGatewayReconnectAndLimit(t *testing.T) {
	l := ledger{dir: t.TempDir(), now: time.Now}
	var dialed atomic.Bool
	g := gateway{ledger: &l, live: make(map[[32]byte]int), dial: func(context.Context, string, string) (net.Conn, error) {
		dialed.Store(true)
		return nil, tg.ErrDenied
	}}
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	key := [32]byte(pub)
	check := func(dst string, code byte, used uint64) {
		t.Helper()
		c, s := net.Pipe()
		defer c.Close()
		go g.serve(s)
		c.SetDeadline(time.Now().Add(2 * time.Second))
		var challenge [32]byte
		if _, err := io.ReadFull(c, challenge[:]); err != nil {
			t.Fatal(err)
		}
		msg := append(append([]byte{}, pub...), byte(len(dst)))
		msg = append(msg, dst...)
		data := append(append([]byte("nova-telegram/1:"), challenge[:]...), dst...)
		if _, err := c.Write(append(msg, ed25519.Sign(priv, data)...)); err != nil {
			t.Fatal(err)
		}
		var b [17]byte
		if _, err := io.ReadFull(c, b[:]); err != nil || b[0] != code || binary.BigEndian.Uint64(b[1:]) != used || dialed.Load() {
			t.Fatal("wrong quota on reconnect", err)
		}
	}
	check("", tg.OK, 0)
	l.take(key, 1234)
	check("", tg.OK, 1234)
	l.take(key, tg.Limit-1234)
	check("", tg.Exhausted, tg.Limit)
	check("149.154.167.99:443", tg.Exhausted, tg.Limit)
}

func TestCounters(t *testing.T) {
	now := time.Date(2026, 12, 18, 20, 59, 59, 0, time.UTC)
	l := ledger{dir: t.TempDir(), now: func() time.Time { return now }}
	key := [32]byte{1}
	s, n, err := l.take(key, tg.Limit-43)
	if n != tg.Limit-43 || err != nil || s.Reset != now.Unix()+1 {
		t.Fatal("wrong Moscow reset", s, n, err)
	}
	var w sync.WaitGroup
	var sum atomic.Int64
	for i := 0; i < 20; i++ {
		w.Add(1)
		go func() {
			defer w.Done()
			var out bytes.Buffer
			l.copy(key, &out, bytes.NewReader(make([]byte, 9)), func() {})
			sum.Add(int64(out.Len()))
		}()
	}
	w.Wait()
	if sum.Load() != 43 {
		t.Fatal("concurrent overrun", sum.Load())
	}
	restarted := ledger{dir: l.dir, now: l.now}
	if s, n, e := restarted.take(key, 1); s.Used != tg.Limit || n != 0 || e != tg.ErrLimit {
		t.Fatal(s, n, e)
	}
	if s, n, e := restarted.take([32]byte{2}, 19); s.Used != 19 || n != 19 || e != nil {
		t.Fatal(s, n, e)
	}
	now = now.Add(time.Second)
	if s, n, e := restarted.take(key, 9); s.Used != 9 || s.Reset != now.Unix()+86400 || n != 9 || e != nil {
		t.Fatal(s, n, e)
	}
	restarted.clean()
	if s, _, _ := restarted.take(key, 0); s.Used != 9 {
		t.Fatal("cleanup removed today")
	}
}
func TestNoResetAtOmskMidnight(t *testing.T) {
	now := time.Date(2026, 12, 31, 17, 59, 59, 0, time.UTC)
	l := ledger{dir: t.TempDir(), now: func() time.Time { return now }}
	key := [32]byte{42}
	reset := time.Date(2026, 12, 31, 21, 0, 0, 0, time.UTC)
	if s, _, err := l.take(key, 123); err != nil || s.Reset != reset.Unix() {
		t.Fatal(s, err)
	}
	now = now.Add(time.Second)
	l.clean()
	if s, _, err := l.take(key, 1); err != nil || s.Used != 124 || s.Reset != reset.Unix() {
		t.Fatal(s, err)
	}
	now = reset
	if s, _, err := l.take(key, 1); err != nil || s.Used != 1 || s.Reset != reset.Add(24*time.Hour).Unix() {
		t.Fatal(s, err)
	}
}
func TestServerFilter(t *testing.T) {
	var dialed atomic.Bool
	l := ledger{dir: t.TempDir(), now: time.Now}
	g := gateway{ledger: &l, live: make(map[[32]byte]int), dial: func(context.Context, string, string) (net.Conn, error) { dialed.Store(true); return nil, tg.ErrDenied }}
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	for _, target := range []string{"127.0.0.1:443", "example.org:443", "149.154.160.1:25", "[::1]:80", "1.1.1.1:443"} {
		c, s := net.Pipe()
		go g.serve(s)
		c.SetDeadline(time.Now().Add(2 * time.Second))
		var nonce [32]byte
		if _, err := io.ReadFull(c, nonce[:]); err != nil {
			t.Fatal(err)
		}
		body := append(append([]byte{}, pub...), byte(len(target)))
		body = append(body, target...)
		body = append(body, ed25519.Sign(priv, append(append([]byte("nova-telegram/1:"), nonce[:]...), target...))...)
		if _, err := c.Write(body); err != nil {
			t.Fatal(err)
		}
		var msg [17]byte
		if _, err := io.ReadFull(c, msg[:]); err != nil || msg[0] != tg.Denied || dialed.Load() {
			t.Fatal("not denied", err)
		}
		c.Close()
	}
}
