package telegram

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/netip"
	"strings"
	"sync"
	"time"

	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/transport/internet"
	xh "github.com/xtls/xray-core/transport/internet/splithttp"
	"github.com/xtls/xray-core/transport/internet/stat"
	"github.com/xtls/xray-core/transport/internet/tls"
)

const Path = "/nova-telegram/v1/"
const Limit = 50_000_000 // decimal MB, application bytes, both directions
const (
	OK byte = iota
	Exhausted
	Denied
	Unavailable
)

var ErrLimit = errors.New("daily Telegram limit")
var ErrDenied = errors.New("not a Telegram destination")
var ErrService = errors.New("Telegram gateway unavailable")

// XHTTP is the same transport on the two ends. There is no generic proxy,
// Xray management API, shared user UUID or subscription on this listener.
func transport() *internet.MemoryStreamConfig {
	return &internet.MemoryStreamConfig{ProtocolName: "splithttp", ProtocolSettings: &xh.Config{
		Path: Path, Mode: "packet-up", UplinkHTTPMethod: "GET", UplinkDataPlacement: "header", UplinkDataKey: "X-Data",
		ScMaxEachPostBytes:   &xh.RangeConfig{From: 3072, To: 3072},
		UplinkChunkSize:      &xh.RangeConfig{From: 4096, To: 4096},
		ScMinPostsIntervalMs: &xh.RangeConfig{From: 10, To: 10},
		XPaddingBytes:        &xh.RangeConfig{From: 100, To: 200},
		ServerMaxHeaderBytes: 16384,
	}}
}

func Listen(port uint16, accept func(net.Conn)) (internet.Listener, error) {
	return xh.ListenXH(context.Background(), xnet.LocalHostIP, xnet.Port(port), transport(), func(c stat.Connection) { accept(c) })
}

// The server sends a one-use nonce before the client signs the exact IP and
// port. The seed never leaves the device. An empty destination means quota only.
const domain = "nova-telegram/1:"

func statement(challenge []byte, target string) []byte {
	m := append([]byte(domain), challenge...)
	return append(m, target...)
}

func Authenticate(c net.Conn) (key [32]byte, target string, err error) {
	var nonce [32]byte
	rand.Read(nonce[:])
	if _, err = c.Write(nonce[:]); err != nil {
		return
	}
	var head [33]byte
	if _, err = io.ReadFull(c, head[:]); err != nil {
		return
	}
	if head[32] > 240 {
		err = ErrDenied
		return
	}
	signed := make([]byte, int(head[32])+ed25519.SignatureSize)
	if _, err = io.ReadFull(c, signed); err != nil {
		return
	}
	copy(key[:], head[:32])
	target = string(signed[:head[32]])
	if !ed25519.Verify(key[:], statement(nonce[:], target), signed[head[32]:]) {
		err = ErrDenied
	}
	return
}

type Status struct {
	Used  uint64
	Reset int64
}

func Reply(w io.Writer, code byte, status Status) error {
	var b [17]byte
	b[0] = code
	binary.BigEndian.PutUint64(b[1:], status.Used)
	binary.BigEndian.PutUint64(b[9:], uint64(status.Reset))
	_, err := w.Write(b[:])
	return err
}

type Client struct {
	key         ed25519.PrivateKey
	dest        xnet.Destination
	stream      *internet.MemoryStreamConfig
	mu          sync.Mutex
	status      Status
	refreshed   time.Time
	fetching    bool
	unreachable bool
	opening     chan struct{}
}

func NewClient(endpoint string, seed []byte) (*Client, error) {
	addr, host, ok := strings.Cut(endpoint, "|")
	valid := func(name string) bool {
		return len(name) > 0 && len(name) <= 253 && strings.Trim(name, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-") == ""
	}
	if !ok || !valid(addr) || !valid(host) || len(seed) != ed25519.SeedSize {
		return nil, ErrService
	}
	cfg := transport()
	cfg.ProtocolSettings.(*xh.Config).Host = host
	cfg.SecurityType = "tls"
	cfg.SecuritySettings = &tls.Config{ServerName: host, NextProtocol: []string{"h2"}}
	return &Client{key: ed25519.NewKeyFromSeed(seed), dest: xnet.TCPDestination(xnet.ParseAddress(addr), 443), stream: cfg, opening: make(chan struct{}, 16)}, nil
}

func (c *Client) handshake(conn net.Conn, target string) (Status, error) {
	var nonce [32]byte
	if _, err := io.ReadFull(conn, nonce[:]); err != nil {
		return Status{}, ErrService
	}
	data := append([]byte{}, c.key[32:]...)
	data = append(data, byte(len(target)))
	data = append(data, target...)
	data = append(data, ed25519.Sign(c.key, statement(nonce[:], target))...)
	if _, err := conn.Write(data); err != nil {
		return Status{}, ErrService
	}
	var b [17]byte
	if _, err := io.ReadFull(conn, b[:]); err != nil {
		return Status{}, ErrService
	}
	v := Status{binary.BigEndian.Uint64(b[1:]), int64(binary.BigEndian.Uint64(b[9:]))}
	if v.Used > Limit || v.Reset <= 0 {
		return Status{}, ErrService
	}
	switch b[0] {
	case OK:
		return v, nil
	case Exhausted:
		return v, ErrLimit
	case Denied:
		return v, ErrDenied
	default:
		return v, ErrService
	}
}

// XHTTP may wait for GotConn even after the caller cancels, and splitConn
// has no socket deadlines. Bound the wait and close late arrivals exactly once.
func (c *Client) open(ctx context.Context, target string) (net.Conn, error) {
	select {
	case c.opening <- struct{}{}:
	default:
		return nil, ErrService
	}
	wait, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	type reply struct {
		conn   net.Conn
		status Status
		err    error
	}
	ready := make(chan reply)
	go func() {
		defer func() { <-c.opening }()
		raw, err := xh.Dial(ctx, c.dest, c.stream)
		r := reply{err: ErrService}
		if err == nil {
			r.conn = &oneClose{Conn: raw}
			stop := context.AfterFunc(wait, func() { r.conn.Close() })
			r.status, r.err = c.handshake(r.conn, target)
			stop()
		}
		select {
		case ready <- r:
		case <-wait.Done():
			if r.conn != nil {
				r.conn.Close()
			}
		}
	}()
	var result reply
	select {
	case result = <-ready:
	case <-wait.Done():
		return nil, ErrService
	}
	conn, status, err := result.conn, result.status, result.err
	if conn == nil {
		return nil, ErrService
	}
	if err == nil || err == ErrLimit {
		c.mu.Lock()
		if status.Reset > c.status.Reset || (status.Reset == c.status.Reset && status.Used >= c.status.Used) {
			c.status = status
		}
		c.refreshed = time.Now()
		c.unreachable = false
		c.mu.Unlock()
	}
	if err != nil || ctx.Err() != nil {
		conn.Close()
		if err == nil {
			err = ctx.Err()
		}
		return nil, err
	}
	return conn, nil
}

type oneClose struct {
	net.Conn
	once sync.Once
}

func (c *oneClose) Close() (err error) {
	c.once.Do(func() { err = c.Conn.Close() })
	return err
}

func (c *Client) Dial(ctx context.Context, to netip.AddrPort) (net.Conn, error) {
	if !Allowed(to) {
		return nil, ErrDenied
	}
	c.mu.Lock()
	exhausted := c.status.Used >= Limit && time.Now().Unix() < c.status.Reset && time.Since(c.refreshed) < time.Minute
	c.mu.Unlock()
	if exhausted {
		return nil, ErrLimit
	}
	return c.open(ctx, to.String())
}

func (c *Client) Query(ctx context.Context) (Status, error) {
	conn, err := c.open(ctx, "")
	if conn != nil {
		conn.Close()
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.status, err
}

// Poll runs on the packet provider's control queue. Only refresh on demand,
// without an idle polling loop or an unrelated public connectivity probe.
func (c *Client) Poll(ctx context.Context, refresh bool) (Status, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	rolled := c.status.Reset > c.refreshed.Unix() && time.Now().Unix() >= c.status.Reset
	stale := time.Since(c.refreshed) > 25*time.Second || rolled
	if (stale || refresh) && !c.fetching && ctx.Err() == nil {
		c.fetching = true
		go func() {
			_, err := c.Query(ctx)
			c.mu.Lock()
			defer c.mu.Unlock()
			c.fetching = false
			if err != nil && err != ErrLimit {
				c.unreachable = true
				c.refreshed = time.Now()
			}
		}()
	}
	if c.fetching && (rolled || refresh || c.unreachable) {
		return Status{}, false
	}
	return c.status, c.unreachable
}
