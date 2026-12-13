package novalink

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"io"
	"net"
	"net/netip"
	"strconv"
	"sync"
	"time"

	quic "github.com/apernet/quic-go"
	"github.com/pion/logging"
	"github.com/pion/stun/v3"
	"github.com/pion/turn/v5"
)

type Config struct {
	Gateway, Relay, Username, Password string
	Certificate, Key                   []byte
	Tag                                string
}

// ProbeRelay sends a single STUN binding request over TLS, without credentials.
// No TURN allocation or VPN gateway connection is made.
func ProbeRelay(address string, roots *x509.CertPool) string {
	host, port, e := net.SplitHostPort(address)
	n, pe := strconv.ParseUint(port, 10, 16)
	if e != nil || pe != nil || n == 0 || host == "" || len(address) > 260 {
		return "profile"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	raw, e := new(net.Dialer).DialContext(ctx, "tcp", address)
	if e != nil {
		return "tcp"
	}
	defer raw.Close()
	end, _ := ctx.Deadline()
	raw.SetDeadline(end)
	conn := tls.Client(raw, &tls.Config{ServerName: host, RootCAs: roots, MinVersion: tls.VersionTLS12})
	if conn.HandshakeContext(ctx) != nil {
		return "tls"
	}
	msg := stun.MustBuild(stun.TransactionID, stun.BindingRequest)
	if _, e = conn.Write(msg.Raw); e != nil {
		return "binding"
	}
	packet := turn.NewSTUNConn(conn)
	data := make([]byte, 4096)
	size, _, e := packet.ReadFrom(data)
	if e != nil {
		return "binding"
	}
	response := &stun.Message{Raw: data[:size]}
	var addr stun.XORMappedAddress
	if response.Decode() != nil || response.TransactionID != msg.TransactionID || response.Type != stun.BindingSuccess || addr.GetFrom(response) != nil {
		return "binding"
	}
	return "ok"
}

type Client struct {
	cfg   Config
	conn  *quic.Conn
	roots *x509.CertPool
	close func()
	gate  chan struct{}
	retry time.Time
}

func Connect(ctx context.Context, cfg Config) (*Client, error) {
	return connect(ctx, cfg, nil)
}
func connect(ctx context.Context, cfg Config, relayRoots *x509.CertPool) (*Client, error) {
	c := &Client{cfg: cfg, roots: relayRoots, gate: make(chan struct{}, 1)}
	if err := c.join(ctx); err != nil {
		return nil, err
	}
	return c, nil
}
func (c *Client) Close() {
	c.gate <- struct{}{}
	defer func() { <-c.gate }()
	if c.close != nil {
		c.close()
		c.close = nil
	}
}
func (c *Client) Dial(ctx context.Context, network, address string) (net.Conn, error) {
	select {
	case c.gate <- struct{}{}:
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	conn, err := c.session(ctx)
	<-c.gate
	if err != nil {
		return nil, err
	}
	return open(ctx, conn, network, address)
}
func (c *Client) session(ctx context.Context) (*quic.Conn, error) {
	if c.close == nil {
		return nil, net.ErrClosed
	}
	if c.conn.Context().Err() != nil {
		if time.Now().Before(c.retry) {
			return nil, net.ErrClosed
		}
		c.close()
		if err := c.join(ctx); err != nil {
			c.retry = time.Now().Add(4 * time.Second)
			return nil, err
		}
	}
	return c.conn, nil
}
func (c *Client) join(parent context.Context) error {
	p := c.cfg
	gw, e := netip.ParseAddrPort(p.Gateway)
	if e != nil || !gw.Addr().Is4() || gw.Port() == 0 || len(p.Key) != 32 || len(p.Certificate) > 4096 {
		return errFrame
	}
	cert, e := x509.ParseCertificate(p.Certificate)
	if e != nil || cert.VerifyHostname(serverName) != nil {
		return errFrame
	}
	pool := x509.NewCertPool()
	pool.AddCert(cert)
	host, port, e := net.SplitHostPort(p.Relay)
	n, pe := strconv.ParseUint(port, 10, 16)
	if e != nil || pe != nil || n == 0 || host == "" || p.Username == "" || p.Password == "" || len(p.Username) > 512 || len(p.Password) > 512 {
		return errFrame
	}
	ctx, cancel := context.WithTimeout(parent, 19*time.Second)
	defer cancel()
	dialer := tls.Dialer{Config: &tls.Config{ServerName: host, RootCAs: c.roots, MinVersion: tls.VersionTLS12}}
	raw, e := dialer.DialContext(ctx, "tcp", p.Relay)
	if e != nil {
		return errors.New("TURN TLS unavailable")
	}
	abort := context.AfterFunc(ctx, func() { raw.Close() })
	defer abort()
	log := logging.NewDefaultLoggerFactory()
	log.Writer = io.Discard
	addr := raw.RemoteAddr().String()
	tc, e := turn.NewClient(&turn.ClientConfig{TURNServerAddr: addr, Conn: turn.NewSTUNConn(raw), Username: p.Username, Password: p.Password, LoggerFactory: log, RTO: 300 * time.Millisecond})
	if e != nil {
		raw.Close()
		return errFrame
	}
	if e = tc.Listen(); e != nil {
		raw.Close()
		tc.Close()
		return errors.New("TURN listener failed")
	}
	stop := context.AfterFunc(ctx, tc.Close)
	relay, e := tc.Allocate()
	stop()
	if e != nil {
		raw.Close()
		tc.Close()
		return errors.New("TURN allocation failed")
	}
	var conn *quic.Conn
	cleanup := sync.OnceFunc(func() {
		raw.SetWriteDeadline(time.Now().Add(time.Second))
		if conn != nil {
			conn.CloseWithError(0, "")
		}
		relay.Close()
		tc.Close()
		raw.Close()
	})
	ok := false
	defer func() {
		if !ok {
			cleanup()
		}
	}()
	conn, e = quic.Dial(ctx, relay, net.UDPAddrFromAddrPort(gw), &tls.Config{RootCAs: pool, ServerName: serverName, NextProtos: []string{protocol}, MinVersion: tls.VersionTLS13}, settings())
	if e != nil {
		return errors.New("gateway handshake failed")
	}
	// The first stream authenticates the client before any destination is sent.
	s, e := conn.OpenStreamSync(ctx)
	if e != nil {
		return errDenied
	}
	defer s.Close()
	end, _ := ctx.Deadline()
	s.SetDeadline(end)
	if _, e = s.Write(p.Key); e != nil {
		return errDenied
	}
	var ack [1]byte
	if _, e = io.ReadFull(s, ack[:]); e != nil || ack[0] != 0 || !abort() || ctx.Err() != nil {
		return errDenied
	}
	c.conn = conn
	c.close = cleanup
	ok = true
	return nil
}
