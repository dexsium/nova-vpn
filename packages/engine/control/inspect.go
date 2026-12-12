package control

import (
	"bufio"
	"bytes"
	"context"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"golang.org/x/net/icmp"
	"golang.org/x/net/ipv4"
	"golang.org/x/net/ipv6"
)

type inspection struct {
	Host, SNI, Mode string
	Port            int
}

type measurement struct {
	Stage, Code                         string
	Total                               int64
	Addresses                           []string
	DNS, Ping, TCP, TLS, HTTP, Transfer *int64
	Version                             string
	Matches                             *bool
	Before, After                       int64
	Status                              int
	Bytes                               int64
}

var active struct {
	sync.Mutex
	ctx     context.Context
	cancel  context.CancelFunc
	running bool
}

// Reserve before dispatch so Stop works even before the background task starts.
func BeginInspection() bool {
	active.Lock()
	defer active.Unlock()
	if active.cancel != nil {
		return false
	}
	active.ctx, active.cancel = context.WithTimeout(context.Background(), 18*time.Second)
	return true
}

func StopInspection() {
	active.Lock()
	defer active.Unlock()
	if active.cancel != nil {
		active.cancel()
	}
}

func Inspect(data []byte) []byte {
	active.Lock()
	if active.cancel == nil || active.running {
		active.Unlock()
		return nil
	}
	active.running = true
	ctx := active.ctx
	active.Unlock()
	defer func() {
		active.Lock()
		active.cancel()
		active.ctx = nil
		active.cancel = nil
		active.running = false
		active.Unlock()
	}()
	var q inspection
	if len(data) > 2048 || json.Unmarshal(data, &q) != nil {
		return nil
	}
	out, _ := json.Marshal(measure(ctx, q, nil))
	return out
}

func domain(s string) bool {
	if len(s) > 253 || net.ParseIP(s) != nil || strings.Trim(s, "0123456789.") == "" {
		return false
	}
	for _, label := range strings.Split(s, ".") {
		if len(label) == 0 || len(label) > 63 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for _, c := range label {
			if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
				return false
			}
		}
	}
	return true
}

func (q inspection) valid() bool {
	if net.ParseIP(q.Host) == nil && !domain(q.Host) {
		return false
	}
	if q.Port < 1 || q.Port > 65535 {
		return false
	}
	switch q.Mode {
	case "dns":
		return domain(q.Host) && q.SNI == ""
	case "ping", "tcp", "http":
		return q.SNI == ""
	case "tls", "https", "sample":
		return domain(q.SNI)
	}
	return false
}

func took(start time.Time) *int64 {
	n := time.Since(start).Milliseconds()
	return &n
}

func reason(err error) string {
	var ne net.Error
	var dns *net.DNSError
	var hdr tls.RecordHeaderError
	switch {
	case err == nil:
		return "ok"
	case errors.Is(err, context.Canceled):
		return "cancelled"
	case errors.As(err, &ne) && ne.Timeout():
		return "timeout"
	case errors.As(err, &dns) && dns.IsNotFound:
		return "notFound"
	case errors.Is(err, syscall.ECONNREFUSED):
		return "refused"
	case errors.Is(err, syscall.ECONNRESET):
		return "reset"
	case errors.Is(err, syscall.ENETUNREACH), errors.Is(err, syscall.EHOSTUNREACH):
		return "unreachable"
	case errors.Is(err, syscall.EPERM), errors.Is(err, syscall.EACCES):
		return "denied"
	case errors.Is(err, io.EOF), errors.Is(err, io.ErrUnexpectedEOF):
		return "eof"
	case errors.As(err, &hdr):
		return "notTLS"
	default:
		return "failed"
	}
}

func measure(ctx context.Context, q inspection, roots *x509.CertPool) (r measurement) {
	start := time.Now()
	defer func() {
		r.Total = *took(start)
		if ctx.Err() != nil {
			r.Code = reason(ctx.Err())
		}
	}()
	if !q.valid() {
		r.Stage = "input"
		r.Code = "invalid"
		return
	}
	if ctx.Err() != nil {
		return
	}
	ip := net.ParseIP(q.Host)
	if ip == nil {
		r.Stage = "dns"
		lookup, cancel := context.WithTimeout(ctx, 5*time.Second)
		list, err := net.DefaultResolver.LookupIPAddr(lookup, q.Host)
		cancel()
		r.DNS = took(start)
		if err != nil {
			r.Code = reason(err)
			return
		}
		for _, item := range list {
			if item.IP == nil || item.Zone != "" {
				continue
			}
			if ip == nil {
				ip = item.IP
			}
			r.Addresses = append(r.Addresses, item.IP.String())
			if len(r.Addresses) == 16 {
				break
			}
		}
		if ip == nil {
			r.Code = "notFound"
			return
		}
		if q.Mode == "dns" {
			r.Code = "ok"
			return
		}
	} else {
		r.Addresses = []string{ip.String()}
	}
	if ip.IsMulticast() || ip.IsUnspecified() || ip.Equal(net.IPv4bcast) {
		r.Stage = "input"
		r.Code = "invalid"
		return
	}
	t := time.Now()
	if q.Mode == "ping" {
		r.Stage = "ping"
		r.Code = echo(ctx, ip)
		r.Ping = took(t)
		return
	}
	r.Stage = "tcp"
	dialer := net.Dialer{Timeout: 5 * time.Second}
	raw, err := dialer.DialContext(ctx, "tcp", net.JoinHostPort(ip.String(), strconv.Itoa(q.Port)))
	r.TCP = took(t)
	if err != nil || q.Mode == "tcp" {
		if raw != nil {
			raw.Close()
		}
		r.Code = reason(err)
		return
	}
	defer raw.Close()
	stop := context.AfterFunc(ctx, func() { raw.Close() })
	defer stop()
	var conn net.Conn = raw
	scheme, host := "http", q.Host
	if q.Mode != "http" {
		r.Stage = "tls"
		t = time.Now()
		client := tls.Client(raw, &tls.Config{RootCAs: roots, ServerName: q.SNI, MinVersion: tls.VersionTLS12})
		handshake, cancel := context.WithTimeout(ctx, 6*time.Second)
		err = client.HandshakeContext(handshake)
		cancel()
		r.TLS = took(t)
		state := client.ConnectionState()
		certs := state.PeerCertificates
		var failure *tls.CertificateVerificationError
		if errors.As(err, &failure) {
			certs = failure.UnverifiedCertificates
		}
		if len(certs) > 0 {
			leaf := certs[0]
			r.Before, r.After = leaf.NotBefore.Unix(), leaf.NotAfter.Unix()
			match := leaf.VerifyHostname(q.SNI) == nil
			r.Matches = &match
			if failure != nil {
				switch {
				case time.Now().After(leaf.NotAfter):
					r.Code = "expired"
				case time.Now().Before(leaf.NotBefore):
					r.Code = "early"
				case !match:
					r.Code = "mismatch"
				default:
					r.Code = "untrusted"
				}
				return
			}
		}
		if err != nil {
			r.Code = reason(err)
			return
		}
		r.Version = tls.VersionName(state.Version)
		if q.Mode == "tls" {
			r.Code = "ok"
			return
		}
		conn, scheme, host = client, "https", q.SNI
	}
	r.Stage = "http"
	method := "HEAD"
	if q.Mode == "sample" {
		method = "GET"
	}
	authority := net.JoinHostPort(host, strconv.Itoa(q.Port))
	if scheme == "http" && q.Port == 80 || scheme == "https" && q.Port == 443 {
		authority = strings.TrimSuffix(authority, ":"+strconv.Itoa(q.Port))
	}
	req, err := http.NewRequestWithContext(ctx, method, scheme+"://"+authority+"/", nil)
	if err != nil {
		r.Code = "invalid"
		return
	}
	req.Header.Set("User-Agent", "NovaVPN")
	req.Header.Set("Accept-Encoding", "identity")
	req.Close = true
	t = time.Now()
	// Use the very same socket. No redirects, cookies, proxies or secondary requests.
	if err = req.Write(conn); err != nil {
		r.HTTP = took(t)
		r.Code = reason(err)
		return
	}
	limited := &io.LimitedReader{R: conn, N: 64 << 10}
	res, err := http.ReadResponse(bufio.NewReader(limited), req)
	r.HTTP = took(t)
	if err != nil {
		r.Code = reason(err)
		return
	}
	r.Status = res.StatusCode
	r.Code = "ok"
	if q.Mode == "sample" {
		if res.StatusCode < 200 || res.StatusCode >= 300 {
			r.Code = "noSample"
			return
		}
		r.Stage = "sample"
		limited.N = 256 << 10
		r.Bytes, err = io.Copy(io.Discard, io.LimitReader(res.Body, 256<<10))
		r.Transfer = took(t)
		r.Code = reason(err)
		if err == nil && r.Bytes == 0 {
			r.Code = "noSample"
		}
	}
	// Closing raw instead of draining a possibly unbounded body is intentional.
	return
}

func echo(ctx context.Context, ip net.IP) string {
	var request, reply icmp.Type = ipv4.ICMPTypeEcho, ipv4.ICMPTypeEchoReply
	network, bind, proto := "udp4", "0.0.0.0", 1
	if ip.To4() == nil {
		network, bind, proto = "udp6", "::", 58
		request, reply = ipv6.ICMPTypeEchoRequest, ipv6.ICMPTypeEchoReply
	}
	c, err := icmp.ListenPacket(network, bind)
	if err != nil {
		return "icmpUnavailable"
	}
	defer c.Close()
	stop := context.AfterFunc(ctx, func() { c.Close() })
	defer stop()
	if c.SetDeadline(time.Now().Add(3*time.Second)) != nil {
		return "icmpUnavailable"
	}
	nonce := make([]byte, 16)
	rand.Read(nonce)
	msg := icmp.Message{Type: request, Body: &icmp.Echo{ID: int(nonce[0]) + 1, Seq: 1, Data: nonce}}
	data, err := msg.Marshal(nil)
	if err != nil {
		return "failed"
	}
	if _, err = c.WriteTo(data, &net.UDPAddr{IP: ip}); err != nil {
		return reason(err)
	}
	buf := make([]byte, 1500)
	for {
		n, peer, err := c.ReadFrom(buf)
		if err != nil {
			return reason(err)
		}
		addr, ok := peer.(*net.UDPAddr)
		if !ok || !addr.IP.Equal(ip) {
			continue
		}
		packet, err := icmp.ParseMessage(proto, buf[:n])
		if err != nil || packet.Type != reply || packet.Code != 0 {
			continue
		}
		if e, ok := packet.Body.(*icmp.Echo); ok && e.Seq == 1 && bytes.Equal(e.Data, nonce) {
			return "ok"
		}
	}
}
