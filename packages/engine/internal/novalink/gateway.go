package novalink

import (
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"errors"
	"io"
	"math/big"
	"net"
	"net/netip"
	"strconv"
	"time"

	quic "github.com/apernet/quic-go"
)

type Identity struct {
	Certificate, Private, Key []byte
}

func Generate() (Identity, error) {
	return generate(nil)
}
func generate(ip []net.IP) (Identity, error) {
	var id Identity
	pub, key, err := ed25519.GenerateKey(rand.Reader)
	if err != nil {
		return id, err
	}
	now := time.Now()
	cert := &x509.Certificate{SerialNumber: big.NewInt(now.UnixNano()), DNSNames: []string{serverName}, IPAddresses: ip,
		NotBefore: now.Add(-time.Hour), NotAfter: now.AddDate(1, 0, 0),
		KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}}
	id.Certificate, err = x509.CreateCertificate(rand.Reader, cert, cert, pub, key)
	if err != nil {
		return id, err
	}
	id.Private = key
	id.Key = make([]byte, 32)
	rand.Read(id.Key)
	return id, nil
}

type dialer func(context.Context, string, string) (net.Conn, error)

func Serve(ctx context.Context, socket net.PacketConn, id Identity) error {
	return serve(ctx, socket, id, dialPublic)
}
func serve(ctx context.Context, socket net.PacketConn, id Identity, dial dialer) error {
	if len(id.Private) != ed25519.PrivateKeySize || len(id.Key) != 32 {
		return errFrame
	}
	cert, e := x509.ParseCertificate(id.Certificate)
	key := ed25519.PrivateKey(id.Private)
	if e != nil || !key.Public().(ed25519.PublicKey).Equal(cert.PublicKey) || cert.VerifyHostname(serverName) != nil || time.Now().After(cert.NotAfter) {
		return errFrame
	}
	listener, e := quic.Listen(socket, serverTLS(tls.Certificate{Certificate: [][]byte{id.Certificate}, PrivateKey: key}), settings())
	if e != nil {
		return e
	}
	defer listener.Close()
	slots := make(chan struct{}, 32)
	flows := make(chan struct{}, 256)
	for {
		c, e := listener.Accept(ctx)
		if e != nil {
			return e
		}
		select {
		case slots <- struct{}{}:
			go func() {
				defer func() { <-slots }()
				defer c.CloseWithError(0, "")
				serveSession(ctx, c, id.Key, dial, flows)
			}()
		default:
			c.CloseWithError(1, "")
		}
	}
}
func serveSession(ctx context.Context, c *quic.Conn, key []byte, dial dialer, slots chan struct{}) {
	auth, cancel := context.WithTimeout(ctx, 6*time.Second)
	defer cancel()
	s, e := c.AcceptStream(auth)
	if e != nil || s.StreamID() != 0 {
		return
	}
	s.SetDeadline(time.Now().Add(4 * time.Second))
	var got [32]byte
	if _, e = io.ReadFull(s, got[:]); e != nil || subtle.ConstantTimeCompare(got[:], key) != 1 {
		return
	}
	if _, e = s.Write([]byte{0}); e != nil {
		return
	}
	s.Close()
	s.CancelRead(0)
	for {
		stream, e := c.AcceptStream(ctx)
		if e != nil {
			return
		}
		select {
		case slots <- struct{}{}:
			go func() {
				defer func() { <-slots }()
				handle(c, stream, dial)
			}()
		default:
			stream.CancelRead(1)
			stream.CancelWrite(1)
		}
	}
}
func handle(c *quic.Conn, s *quic.Stream, dial dialer) {
	f := &flow{Stream: s, parent: c}
	defer f.Close()
	s.SetDeadline(time.Now().Add(10 * time.Second))
	var h [3]byte
	if _, e := io.ReadFull(s, h[:]); e != nil {
		return
	}
	size := int(binary.BigEndian.Uint16(h[1:]))
	if size < 3 || size > 260 || (h[0] != 1 && h[0] != 2) {
		return
	}
	b := make([]byte, size)
	if _, e := io.ReadFull(s, b); e != nil {
		return
	}
	network := "tcp"
	if h[0] == 2 {
		network = "udp"
		f.udp = true
	}
	ctx, cancel := context.WithTimeout(c.Context(), 8*time.Second)
	dst, e := dial(ctx, network, string(b))
	cancel()
	if e != nil {
		s.Write([]byte{1})
		return
	}
	defer dst.Close()
	if _, e = s.Write([]byte{0}); e != nil {
		return
	}
	s.SetDeadline(time.Time{})
	done := make(chan struct{}, 2)
	pump := func(to, from net.Conn) {
		defer func() { done <- struct{}{} }()
		buf := make([]byte, 32768)
		idle := 10 * time.Minute
		if f.udp {
			buf = make([]byte, 65535)
			idle = 90 * time.Second
		}
		for {
			next := time.Now().Add(idle)
			dst.SetDeadline(next)
			f.SetDeadline(next)
			n, e := from.Read(buf)
			if n > 0 || e == nil && f.udp {
				if _, w := to.Write(buf[:n]); w != nil {
					return
				}
			}
			if e != nil {
				return
			}
		}
	}
	go pump(f, dst)
	go pump(dst, f)
	select {
	case <-done:
	case <-c.Context().Done():
	}
}

// Only public destinations. Resolve once and connect to the vetted IP, never
// the original hostname. Block cloud metadata, reserved networks and SMTP.
var reserved = []netip.Prefix{
	netip.MustParsePrefix("0.0.0.0/8"), netip.MustParsePrefix("100.64.0.0/10"),
	netip.MustParsePrefix("192.0.0.0/24"), netip.MustParsePrefix("192.0.2.0/24"),
	netip.MustParsePrefix("192.88.99.0/24"), netip.MustParsePrefix("198.18.0.0/15"),
	netip.MustParsePrefix("198.51.100.0/24"), netip.MustParsePrefix("203.0.113.0/24"),
	netip.MustParsePrefix("240.0.0.0/4"), netip.MustParsePrefix("2001::/23"),
	netip.MustParsePrefix("2001:db8::/32"), netip.MustParsePrefix("2002::/16"),
	netip.MustParsePrefix("168.63.129.16/32"),
}

func public(ip netip.Addr) bool {
	ip = ip.Unmap()
	if !ip.IsGlobalUnicast() || ip.IsPrivate() || ip.Zone() != "" || ip.Is6() && ip.As16()[0]&0xe0 != 0x20 {
		return false
	}
	for _, prefix := range reserved {
		if prefix.Contains(ip) {
			return false
		}
	}
	return true
}
func dialPublic(ctx context.Context, network, address string) (net.Conn, error) {
	host, port, e := net.SplitHostPort(address)
	n, pe := strconv.ParseUint(port, 10, 16)
	if e != nil || pe != nil || host == "" || n == 0 || n == 25 || n == 465 || n == 587 {
		return nil, errDenied
	}
	ips, e := net.DefaultResolver.LookupNetIP(ctx, "ip", host)
	if e != nil || len(ips) == 0 {
		return nil, errDenied
	}
	for _, ip := range ips {
		if !public(ip) {
			return nil, errDenied
		}
	}
	var d net.Dialer
	for _, ip := range ips {
		conn, err := d.DialContext(ctx, network, net.JoinHostPort(ip.String(), port))
		if err == nil {
			return conn, nil
		}
	}
	return nil, errors.New("destination unavailable")
}
