package engine

import (
	"nova.local/engine/internal/telegram"
	"strings"
)

// Never use a default IP route or a global DNS override for a limited host.
func (t *Tunnel) TelegramRoutes() string {
	if t.telegram == nil {
		return ""
	}
	return telegram.Routes()
}

// Wire format: -2 unavailable, -1 checking, otherwise used bytes.
// Only the server grants traffic, independently of this display value.
func (t *Tunnel) TelegramUsed(refresh bool) int64 {
	if t.telegram == nil {
		return -2
	}
	status, failed := t.telegram.Poll(t.ctx, refresh)
	if failed {
		return -2
	}
	if status.Reset == 0 {
		return -1
	}
	return int64(status.Used)
}

// Only these HTTPS names use the device-local service proxy. No default route.
func (t *Tunnel) TelegramProxyPort() int {
	if t.serviceProxy == nil {
		return 0
	}
	return t.serviceProxy.Port()
}
func (t *Tunnel) TelegramServices() string         { return strings.Join(t.services, "\n") }
func (t *Tunnel) TelegramService(host string) bool { return t.services.Allows(host) }
