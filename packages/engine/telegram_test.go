package engine

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"io"
	"net/netip"
	"os"
	"strings"
	"testing"
	"time"

	"nova.local/engine/internal/telegram"
)

// Opt-in only. Check a single unauthenticated MTProto response via the
// app's outbound. Stop before authentication. No accounts or messages.
// https://core.telegram.org/mtproto/samples-auth_key
func TestCDNTelegramRoundTrip(t *testing.T) {
	file := os.Getenv("NOVA_TG_SMOKE")
	if file == "" {
		t.Skip("requires owner-approved external test")
	}
	endpoint, err := os.ReadFile(file)
	if err != nil {
		t.Fatal("missing test address")
	}
	seed := make([]byte, 32)
	rand.Read(seed)
	cfg, _ := json.Marshal(map[string]any{"telegram": map[string]any{
		"seed": seed, "endpoint": strings.TrimSpace(string(endpoint)),
		"tag": "nova-DADDB6AC-BC99-47D2-A25A-F0041DA112A4",
	}})
	tun, err := Start(cfg)
	if err != nil {
		t.Fatal("startup failed")
	}
	defer tun.Stop()
	ctx, cancel := context.WithTimeout(tun.ctx, 30*time.Second)
	defer cancel()
	// Telegram's production DC2, not the web or Bot API endpoint.
	ip := netip.MustParseAddr("149.154.167.51")
	g := tun.generation()
	d := choose(g.Rules, ip, "", "TCP")
	conn, err := tun.connect(ctx, g, ip, 443, false, &d)
	if err != nil {
		t.Fatal("DC connection failed")
	}
	defer conn.Close()
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	req := make([]byte, 42)
	req[0], req[1] = 0xef, 10
	now := time.Now()
	id := uint64(now.Unix())<<32 | ((uint64(now.Nanosecond()) << 32) / 1e9 &^ 3)
	binary.LittleEndian.PutUint64(req[10:], id)
	binary.LittleEndian.PutUint32(req[18:], 20)
	binary.LittleEndian.PutUint32(req[22:], 0xbe7e8ef1)
	rand.Read(req[26:])
	if n, e := conn.Write(req); e != nil || n != len(req) {
		t.Fatal("incomplete request")
	}
	var header [1]byte
	if _, err = io.ReadFull(conn, header[:]); err != nil || header[0] < 16 || header[0] > 126 {
		t.Fatal("invalid reply frame")
	}
	response := make([]byte, int(header[0])*4)
	if _, err = io.ReadFull(conn, response); err != nil || binary.LittleEndian.Uint64(response) != 0 ||
		int(binary.LittleEndian.Uint32(response[16:])) != len(response)-20 ||
		binary.LittleEndian.Uint32(response[20:]) != 0x05162463 || !bytes.Equal(req[26:], response[24:40]) {
		t.Fatal("incomplete resPQ or nonce mismatch")
	}
	t.Log("MTProto resPQ, matching nonce; sent", len(req), "received", 1+len(response))
	conn.Close()
	tun.Stop()
	again, err := Start(cfg)
	if err != nil {
		t.Fatal("reconnect failed")
	}
	defer again.Stop()
	check, done := context.WithTimeout(again.ctx, 20*time.Second)
	defer done()
	status, err := again.telegram.Query(check)
	if err != nil || status.Used != uint64(len(req)+1+len(response)) {
		t.Fatal("reconnect charge mismatch")
	}
	t.Log("same device, new tunnel; quota charged", status.Used)
}

func TestTelegramTunnelIsolation(t *testing.T) {
	tag := "nova-DADDB6AC-BC99-47D2-A25A-F0041DA112A4"
	profile := map[string]any{"telegram": map[string]any{
		"endpoint": "example.org|example.org", "seed": make([]byte, 32), "tag": tag,
	}}
	config, _ := json.Marshal(profile)
	tun, err := Start(config)
	if err != nil {
		t.Fatal(err)
	}
	defer tun.Stop()
	if tun.TelegramRoutes() != telegram.Routes() || tun.generation().Enabled || tun.PrepareRules([]byte("{}")) || tun.CommitRules(1) {
		t.Fatal("guest inherited general routing")
	}
	if tun.hasOutbound(tag) || tun.InternetStatus(tag, true) != internetUnconfirmed || tun.Probe([]byte("{}")) != nil {
		t.Fatal("guest allowed unrestricted diagnostic probes")
	}
	for _, target := range []struct {
		ip  string
		udp bool
	}{
		{"192.0.2.1", false}, {"2001:db8::1", false}, {"149.154.167.99", true},
	} {
		d := decision{Route: "direct", Transport: "TCP"}
		c, err := tun.connect(context.Background(), tun.generation(), netip.MustParseAddr(target.ip), 443, target.udp, &d)
		if err == nil || c != nil {
			t.Fatal("invalid direct fallback")
		}
	}
	profile["outbounds"] = []any{}
	bad, _ := json.Marshal(profile)
	if extra, err := Start(bad); err == nil {
		extra.Stop()
		t.Fatal("ambiguous profile accepted")
	}
}
