package control

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"errors"
	"net/netip"
	"strings"
	"sync"
	"time"

	"github.com/xtls/xray-core/core"
	"github.com/xtls/xray-core/features/outbound"
	_ "github.com/xtls/xray-core/main/distro/all"
	"nova.local/engine/internal/novalink"
	"nova.local/engine/internal/ping"
	"nova.local/engine/internal/telegram"
)

// Xray's system dialer is process-global. Initialize it once in the app,
// never once per concurrent row. The permanent handler only drops traffic.
var pingCore = sync.OnceValues(func() (*core.Instance, error) {
	return core.StartInstance("json", []byte(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"blackhole","tag":"drop"}]}`))
})

// PingRun exposes a single server's measurement and independent cancellation.
// Returning an interface keeps gobind from synthesizing a nullable NSObject.init
// for NewPingRun. Only the factory creates a run with a live context.
type PingRun interface {
	Measure(request, profile []byte) []byte
	Stop()
}

type pingRun struct {
	ctx    context.Context
	cancel context.CancelFunc
}

func NewPingRun() PingRun {
	ctx, cancel := context.WithCancel(context.Background())
	return &pingRun{ctx: ctx, cancel: cancel}
}

func (p *pingRun) Stop() { p.cancel() }

type pingRequest struct {
	ping.Options
	Host string
	Port int
}

func (p *pingRun) Measure(request, profile []byte) []byte {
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
	if q.Method == "TELEGRAM" {
		if q.Timeout < 5 || q.Timeout > 15 || q.Tag == "" || q.URL != "" || q.Host != "" || q.Port != 0 {
			return ping.Result{Code: "invalid"}.JSON()
		}
		ctx, cancel := context.WithTimeout(p.ctx, time.Duration(q.Timeout)*time.Second)
		defer cancel()
		return measureTelegram(ctx, q.Tag, profile).JSON()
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
			TargetStrategy           string `json:"targetStrategy,omitempty"`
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

// Only the guest outbound and a fixed Telegram DC are eligible. URL tests
// through the general proxy and direct connections are deliberately excluded.
func measureTelegram(ctx context.Context, tag string, profile []byte) ping.Result {
	var cfg struct {
		Telegram *struct {
			Endpoint, Tag string
			Seed          []byte
		}
	}
	decoder := json.NewDecoder(bytes.NewReader(profile))
	decoder.DisallowUnknownFields()
	if !json.Valid(profile) || decoder.Decode(&cfg) != nil || cfg.Telegram == nil || cfg.Telegram.Tag != tag {
		return ping.Result{Code: "profile"}
	}
	client, err := telegram.NewClient(cfg.Telegram.Endpoint, cfg.Telegram.Seed)
	if err != nil {
		return ping.Result{Code: "profile"}
	}
	start := time.Now()
	conn, err := client.Dial(ctx, netip.MustParseAddrPort("149.154.167.51:443"))
	if err == nil {
		defer conn.Close()
		_, err = telegram.CheckDC(ctx, conn)
	}
	switch {
	case ctx.Err() == context.Canceled:
		return ping.Result{Code: "cancelled"}
	case ctx.Err() == context.DeadlineExceeded:
		return ping.Result{Code: "timeout"}
	case errors.Is(err, telegram.ErrLimit):
		return ping.Result{Code: "limit"}
	case err != nil:
		return ping.Result{Code: "failed"}
	}
	return ping.Result{Code: "ok", Milliseconds: max(1, time.Since(start).Round(time.Millisecond).Milliseconds())}
}
