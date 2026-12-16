package engine

import (
	"context"
	"errors"
	"io"
	"net"
	"net/netip"
	"syscall"
	"time"
)

// The path comes from Network.framework, never from a hard-coded interface
// name. Zero means no unambiguous physical path, so use the provider default.
func (t *Tunnel) SetPhysicalInterface(index int) {
	if index < 0 {
		index = 0
	}
	s := &t.routes
	s.Lock()
	defer s.Unlock()
	if t.physical.Swap(int64(index)) != int64(index) {
		s.invalidatePath()
	}
}

type directDial func(context.Context, string, netip.AddrPort, int) (net.Conn, error)

var bindDirect func(syscall.RawConn, int, bool) error

func openDirect(ctx context.Context, network string, target netip.AddrPort, index int) (net.Conn, error) {
	dialer := net.Dialer{Timeout: 9 * time.Second}
	v6 := target.Addr().Is6()
	if v6 {
		network += "6"
	} else {
		network += "4"
	}
	if index > 0 && bindDirect != nil {
		dialer.Control = func(_, _ string, raw syscall.RawConn) error { return bindDirect(raw, index, v6) }
	}
	return dialer.DialContext(ctx, network, target.String())
}

// Never persist raw errors. They can contain the endpoint and DNS name.
func failureKind(err error) string {
	var timeout net.Error
	switch {
	case errors.Is(err, io.EOF), errors.Is(err, io.ErrUnexpectedEOF), errors.Is(err, net.ErrClosed):
		return "closed"
	case err == nil:
		return ""
	case errors.Is(err, context.DeadlineExceeded), errors.As(err, &timeout) && timeout.Timeout():
		return "timeout"
	case errors.Is(err, syscall.ENETUNREACH), errors.Is(err, syscall.EHOSTUNREACH), errors.Is(err, syscall.ENETDOWN):
		return "route"
	case errors.Is(err, syscall.EADDRNOTAVAIL), errors.Is(err, syscall.ENODEV):
		return "interface"
	case errors.Is(err, syscall.EACCES), errors.Is(err, syscall.EPERM):
		return "denied"
	case errors.Is(err, syscall.ECONNREFUSED):
		return "refused"
	case errors.Is(err, syscall.ECONNRESET):
		return "reset"
	case errors.Is(err, syscall.ECONNABORTED):
		return "aborted"
	case errors.Is(err, syscall.EPIPE), errors.Is(err, io.ErrClosedPipe):
		return "pipe"
	case errors.Is(err, context.Canceled):
		return "cancelled"
	}
	// gonet wraps tcpip failures as plain text in net.OpError. Only
	// translate exact known constants. Never export arbitrary error text.
	var op *net.OpError
	if errors.As(err, &op) && op.Err != nil {
		switch op.Err.Error() {
		case "connection reset by peer":
			return "reset"
		case "connection aborted", "operation aborted":
			return "aborted"
		case "endpoint is closed for send", "endpoint is closed for receive", "endpoint not connected":
			return "endpoint-closed"
		case "network is unreachable", "no route to host":
			return "route"
		case "operation timed out":
			return "timeout"
		case "connection was refused":
			return "refused"
		}
	}
	return "other"
}
