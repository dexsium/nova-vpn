package control

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"strings"
	"sync"
	"time"

	"github.com/xtls/xray-core/core"
	"github.com/xtls/xray-core/features/outbound"
	_ "github.com/xtls/xray-core/main/distro/all"
	"nova.local/engine/internal/novalink"
	"nova.local/engine/internal/ping"
)

// Xray's system dialer is process-global. Initialize it once in the app,
// never once per concurrent row. The permanent handler only drops traffic.
var pingCore = sync.OnceValues(func() (*core.Instance, error) {
	return core.StartInstance("json", []byte(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"blackhole","tag":"drop"}]}`))
})

// Each server has an independent cancellation handle, including during DNS.
type PingRun struct {
	ctx    context.Context
	cancel context.CancelFunc
}

func NewPingRun() *PingRun {
	ctx, cancel := context.WithCancel(context.Background())
	return &PingRun{ctx: ctx, cancel: cancel}
}

func (p *PingRun) Stop() { p.cancel() }

type pingRequest struct {
	ping.Options
	Host string
	Port int
}

func (p *PingRun) Measure(request, profile []byte) []byte {
	defer p.Stop()
	var q pingRequest
	if len(request) > 8192 || len(profile) > 128<<10 || json.Unmarshal(request, &q) != nil {
		return ping.Result{Code: "invalid"}.JSON()
	}
	if p.ctx.Err() != nil {
		return ping.Result{Code: "cancelled"}.JSON()
	}
	if q.Method == "ICMP" {
		ctx, cancel := context.WithTimeout(p.ctx, 9*time.Second)
		defer cancel()
		r := measure(ctx, inspection{Host: strings.ToLower(q.Host), Port: q.Port, Mode: "ping"}, nil)
		result := ping.Result{Code: r.Code}
		if r.Code == "ok" && r.Ping != nil {
			result.Milliseconds = max(1, *r.Ping)
		}
		return result.JSON()
	}
	if !q.Valid() || q.Tag == "" {
		return ping.Result{Code: "invalid"}.JSON()
	}
	ctx, cancel := context.WithTimeout(p.ctx, time.Duration(q.Timeout)*time.Second)
	defer cancel()
	r := measureProxy(ctx, q.Options, profile)
	if ctx.Err() == context.Canceled {
		r = ping.Result{Code: "cancelled"}
	}
	if ctx.Err() == context.DeadlineExceeded && r.Code != "ok" {
		r = ping.Result{Code: "timeout"}
	}
	return r.JSON()
}

func measureProxy(ctx context.Context, options ping.Options, profile []byte) ping.Result {
	invalid := ping.Result{Code: "profile"}
	// Accept only Nova's single-outbound snapshot. Never start a listener,
	// execute arbitrary routing, or fall back to a direct HTTP client.
	var cfg struct {
		NovaLink  *novalink.Config
		Log       json.RawMessage
		Outbounds []struct {
			Tag                      string
			Protocol                 string
			Settings, StreamSettings json.RawMessage
			Mux                      json.RawMessage `json:"mux,omitempty"`
		}
	}
	decoder := json.NewDecoder(bytes.NewReader(profile))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&cfg) != nil {
		return invalid
	}
	if cfg.NovaLink != nil {
		if len(cfg.Outbounds) != 0 || cfg.NovaLink.Tag != options.Tag {
			return invalid
		}
		link, err := novalink.Connect(ctx, *cfg.NovaLink)
		if err != nil {
			return ping.Result{Code: "failed"}
		}
		defer link.Close()
		return options.Measure(ctx, link.Dial)
	}
	if len(cfg.Outbounds) != 1 || cfg.Outbounds[0].Tag != options.Tag {
		return invalid
	}
	out := &cfg.Outbounds[0]
	switch out.Protocol {
	case "vless", "vmess", "shadowsocks", "trojan", "hysteria":
	default:
		return invalid
	}
	// Xray's Mux.Cool is independent of the transport's XHTTP xmux.
	if options.DisableMux {
		out.Mux = nil
	}
	data, err := json.Marshal(map[string]any{"log": map[string]string{"loglevel": "none"}, "outbounds": cfg.Outbounds})
	if err != nil {
		return invalid
	}
	config, err := core.LoadConfig("json", bytes.NewReader(data))
	if err != nil || len(config.Outbound) != 1 || ctx.Err() != nil {
		return invalid
	}
	instance, err := pingCore()
	if err != nil {
		return invalid
	}
	// A cancelled test and its replacement can briefly overlap, even for
	// the same profile. Never reuse the previous request's handler.
	tag := "ping-" + rand.Text()
	config.Outbound[0].Tag = tag
	if err := core.AddOutboundHandler(instance, config.Outbound[0]); err != nil {
		return invalid
	}
	manager := instance.GetFeature(outbound.ManagerType()).(outbound.Manager)
	defer manager.RemoveHandler(context.Background(), tag)
	handler := manager.GetHandler(tag)
	if handler == nil {
		return invalid
	}
	defer handler.Close()
	return options.Measure(ctx, ping.Xray(instance, tag))
}
