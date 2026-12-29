package main

import (
	"bytes"
	"context"
	"encoding/json"
	"flag"
	"io"
	"log"
	"net"
	"net/netip"
	tg "nova.local/engine/internal/telegram"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"
)

type gateway struct {
	services tg.Services
	lookup   func(context.Context, string) ([]netip.Addr, error)
	ledger   *ledger
	dial     func(context.Context, string, string) (net.Conn, error)
	slots    chan struct{}
	mu       sync.Mutex
	live     map[[32]byte]int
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
	service := strings.TrimPrefix(target, "https:")
	isService := strings.HasPrefix(target, "https:") && g.services.Allows(service)
	to, addrError := netip.ParseAddrPort(target)
	if !isService && (addrError != nil || !tg.Allowed(to)) {
		tg.Reply(c, tg.Denied, status)
		return
	}
	if !g.admit(key) {
		tg.Reply(c, tg.Unavailable, status)
		return
	}
	defer g.release(key)
	ctx, cancel := context.WithTimeout(context.Background(), 7*time.Second)
	var remote net.Conn
	if isService {
		lookup := g.lookup
		if lookup == nil {
			lookup = func(ctx context.Context, h string) ([]netip.Addr, error) {
				return net.DefaultResolver.LookupNetIP(ctx, "ip", h)
			}
		}
		remote, err = tg.PublicHTTPS(ctx, service, lookup, g.dial)
	} else {
		remote, err = g.dial(ctx, "tcp", to.String())
	}
	cancel()
	if err != nil {
		tg.Reply(c, tg.Unavailable, status)
		return
	}
	defer remote.Close()
	if err = tg.Reply(c, tg.OK, status); err != nil {
		return
	}
	var upload io.Reader = c
	if isService {
		hello, e := tg.ClientHello(c, service)
		if e != nil {
			return
		}
		upload = io.MultiReader(bytes.NewReader(hello), c)
	}
	// A partial or exhausted copy closes both halves and wakes the peer reader.
	touch := func() { remote.SetDeadline(time.Now().Add(150 * time.Second)) }
	touch()
	done := make(chan struct{}, 2)
	go func() { g.ledger.copy(key, remote, upload, touch); done <- struct{}{} }()
	go func() { g.ledger.copy(key, c, remote, touch); done <- struct{}{} }()
	<-done
	remote.Close()
	c.Close()
	<-done
}

func main() {
	dir := flag.String("state", "/var/lib/nova-telegram", "private quota directory")
	policy := flag.String("services", "", "private signed-directory service roots")
	flag.Parse()
	var services tg.Services
	if *policy != "" {
		data, e := os.ReadFile(*policy)
		if e != nil || json.Unmarshal(data, &services) != nil || !services.Valid() {
			log.Fatal("service policy unavailable")
		}
	}
	if err := os.MkdirAll(*dir, 0700); err != nil {
		log.Fatal("quota directory unavailable")
	}
	quota := &ledger{dir: *dir, now: time.Now}
	quota.clean()
	g := &gateway{services: services, ledger: quota, dial: (&net.Dialer{}).DialContext, slots: make(chan struct{}, 256), live: make(map[[32]byte]int)}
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
