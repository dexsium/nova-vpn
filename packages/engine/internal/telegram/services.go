package telegram

import (
	"context"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"net/netip"
	"strings"
	"time"

	xtls "github.com/xtls/xray-core/common/protocol/tls"
)

// Services is delivered in the signed directory, never inferred from a URL.
// A root covers itself and subdomains; IP literals and public suffixes are invalid.
type Services []string

func Hostname(name string) bool {
	if name != strings.ToLower(name) || len(name) > 200 || strings.HasSuffix(name, ".") {
		return false
	}
	if _, err := netip.ParseAddr(name); err == nil {
		return false
	}
	labels := strings.Split(name, ".")
	if len(labels) < 2 {
		return false
	}
	for _, label := range labels {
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
func (s Services) Valid() bool {
	if len(s) > 12 {
		return false
	}
	seen := map[string]bool{}
	for _, root := range s {
		if !Hostname(root) || seen[root] {
			return false
		}
		seen[root] = true
	}
	return true
}
func (s Services) Allows(host string) bool {
	if !Hostname(host) {
		return false
	}
	for _, root := range s {
		if host == root || strings.HasSuffix(host, "."+root) {
			return true
		}
	}
	return false
}
func (c *Client) DialHTTPS(ctx context.Context, host string) (net.Conn, error) {
	if !Hostname(host) {
		return nil, ErrDenied
	}
	return c.open(ctx, "https:"+host)
}

// Resolve on the gateway, validate every answer, then dial the literal address.
// DNS rebinding cannot change the chosen address between validation and connect.
func PublicHTTPS(ctx context.Context, host string, lookup func(context.Context, string) ([]netip.Addr, error), dial func(context.Context, string, string) (net.Conn, error)) (net.Conn, error) {
	ips, err := lookup(ctx, host)
	if err != nil || len(ips) == 0 {
		return nil, ErrService
	}
	for _, ip := range ips {
		ip = ip.Unmap()
		if !ip.IsGlobalUnicast() || ip.IsPrivate() || ip.IsLoopback() || ip.IsLinkLocalUnicast() || ip.IsUnspecified() || reserved(ip) {
			return nil, ErrDenied
		}
	}
	for _, ip := range ips {
		c, e := dial(ctx, "tcp", net.JoinHostPort(ip.Unmap().String(), "443"))
		if e == nil {
			return c, nil
		}
		err = e
	}
	return nil, err
}
func reserved(ip netip.Addr) bool {
	for _, p := range []string{"0.0.0.0/8", "100.64.0.0/10", "192.0.0.0/24", "192.0.2.0/24", "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24", "240.0.0.0/4", "2001:db8::/32", "64:ff9b::/96", "64:ff9b:1::/48", "2002::/16"} {
		if netip.MustParsePrefix(p).Contains(ip) {
			return true
		}
	}
	return false
}

// Validate the visible ClientHello name without terminating or altering TLS.
// Unknown/encrypted names are denied; original records are replayed unchanged.
func ClientHello(c net.Conn, host string) ([]byte, error) {
	timer := time.AfterFunc(7*time.Second, func() { c.Close() })
	defer timer.Stop()
	var records, hello []byte
	for len(records) < 32768 {
		header := make([]byte, 5)
		if _, e := io.ReadFull(c, header); e != nil {
			return nil, e
		}
		n := int(binary.BigEndian.Uint16(header[3:]))
		if header[0] != 22 || header[1] != 3 || n == 0 || len(records)+5+n > 32768 {
			return nil, ErrDenied
		}
		body := make([]byte, n)
		if _, e := io.ReadFull(c, body); e != nil {
			return nil, e
		}
		records = append(records, header...)
		records = append(records, body...)
		hello = append(hello, body...)
		if len(hello) < 4 {
			continue
		}
		size := 4 + (int(hello[1]) << 16) + (int(hello[2]) << 8) + int(hello[3])
		if hello[0] != 1 || size > 32768 {
			return nil, ErrDenied
		}
		if len(hello) < size {
			continue
		}
		var h xtls.SniffHeader
		if xtls.ReadClientHello(hello[:size], &h) != nil || h.Domain() != host {
			return nil, ErrDenied
		}
		return records, nil
	}
	return nil, errors.New("TLS header too large")
}
