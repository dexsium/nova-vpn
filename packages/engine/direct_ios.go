//go:build ios

package engine

import (
	"golang.org/x/sys/unix"
	"syscall"
)

func init() {
	bindDirect = func(raw syscall.RawConn, index int, v6 bool) error {
		level, option := unix.IPPROTO_IP, unix.IP_BOUND_IF
		if v6 {
			level, option = unix.IPPROTO_IPV6, unix.IPV6_BOUND_IF
		}
		var sockErr error
		err := raw.Control(func(fd uintptr) { sockErr = unix.SetsockoptInt(int(fd), level, option, index) })
		if err != nil {
			return err
		}
		return sockErr
	}
}
