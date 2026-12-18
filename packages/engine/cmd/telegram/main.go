package main

import (
	"context"
	"flag"
	"log"
	"net"
	"net/netip"
	tg "nova.local/engine/internal/telegram"
	"os"
	"os/signal"
	"sync"
	"syscall"
	"time"
)

type gateway struct {
	ledger *ledger
	dial   func(context.Context, string, string) (net.Conn, error)
	slots  chan struct{}
	mu     sync.Mutex
	live   map[[32]byte]int
}

func (g *gateway) accept(c net.Conn) {
	select {
	case g.slots <- struct{}{}:
		go func() { defer func() { <-g.slots }(); g.serve(c) }()
	default:
		c.Close()
	}
}

func (g *gateway) admit(key [32]byte) bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.live[key] >= 16 {
		return false
	}
	g.live[key]++
	return true
}
func (g *gateway) release(key [32]byte) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.live[key]--
	if g.live[key] == 0 {
		delete(g.live, key)
	}
}

func (g *gateway) serve(c net.Conn) {
	defer c.Close()
	authTimer := time.AfterFunc(15*time.Second, func() { c.Close() })
	key, target, err := tg.Authenticate(c)
	if !authTimer.Stop() || err != nil {
		return
	}
	status, _, err := g.ledger.take(key, 0)
	if err != nil {
		code := tg.Unavailable
		if err == tg.ErrLimit {
			code = tg.Exhausted
		}
		tg.Reply(c, code, status)
		return
	}
	if target == "" {
		tg.Reply(c, tg.OK, status)
		return
	}
	// No proxies, URL handlers, DNS, or hostname-based routing on this service.
	to, err := netip.ParseAddrPort(target)
	if err != nil || !tg.Allowed(to) {
		tg.Reply(c, tg.Denied, status)
		return
	}
	if !g.admit(key) {
		tg.Reply(c, tg.Unavailable, status)
		return
	}
	defer g.release(key)
	ctx, cancel := context.WithTimeout(context.Background(), 7*time.Second)
	remote, err := g.dial(ctx, "tcp", to.String())
	cancel()
	if err != nil {
		tg.Reply(c, tg.Unavailable, status)
		return
	}
	defer remote.Close()
	if err = tg.Reply(c, tg.OK, status); err != nil {
		return
	}
	// A partial or exhausted copy closes both halves and wakes the peer reader.
	touch := func() { remote.SetDeadline(time.Now().Add(150 * time.Second)) }
	touch()
	done := make(chan struct{}, 2)
	go func() { g.ledger.copy(key, remote, c, touch); done <- struct{}{} }()
	go func() { g.ledger.copy(key, c, remote, touch); done <- struct{}{} }()
	<-done
	remote.Close()
	c.Close()
	<-done
}

func main() {
	dir := flag.String("state", "/var/lib/nova-telegram", "private quota directory")
	flag.Parse()
	if err := os.MkdirAll(*dir, 0700); err != nil {
		log.Fatal("quota directory unavailable")
	}
	quota := &ledger{dir: *dir, now: time.Now}
	quota.clean()
	g := &gateway{ledger: quota, dial: (&net.Dialer{}).DialContext, slots: make(chan struct{}, 256), live: make(map[[32]byte]int)}
	ln, err := tg.Listen(18746, g.accept)
	if err != nil {
		log.Fatal("local listener unavailable")
	}
	defer ln.Close()
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	tick := time.NewTicker(time.Hour)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			quota.clean()
		}
	}
}
