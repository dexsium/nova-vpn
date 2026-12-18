package engine

import "nova.local/engine/internal/telegram"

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
