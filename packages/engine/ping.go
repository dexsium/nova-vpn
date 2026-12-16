package engine

import (
	"context"
	"encoding/json"
	"sync"
	"time"

	"nova.local/engine/internal/ping"
)

type activePing struct {
	sync.Mutex
	id     string
	cancel context.CancelFunc
}

// ServerPing uses the running outbound, including an already joined RTC room.
// It must never reconnect the tunnel or change the automatic health signal.
func (t *Tunnel) ServerPing(id string, request []byte) []byte {
	var o ping.Options
	if len(id) != 36 || len(request) > 8192 || json.Unmarshal(request, &o) != nil || !o.Valid() || !t.hasOutbound(o.Tag) {
		return ping.Result{Code: "profile"}.JSON()
	}
	ctx, cancel := context.WithTimeout(t.ctx, time.Duration(o.Timeout)*time.Second)
	t.pings.Lock()
	if t.pings.cancel != nil {
		t.pings.cancel()
	}
	t.pings.id, t.pings.cancel = id, cancel
	t.pings.Unlock()
	defer t.StopPing(id)
	if t.nova != nil {
		return o.Measure(ctx, t.nova.Dial).JSON()
	}
	return o.Measure(ctx, ping.Xray(t.core, o.Tag)).JSON()
}

func (t *Tunnel) StopPing(id string) {
	t.pings.Lock()
	defer t.pings.Unlock()
	if t.pings.id == id && t.pings.cancel != nil {
		t.pings.cancel()
		t.pings.id, t.pings.cancel = "", nil
	}
}
