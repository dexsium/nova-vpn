package control

import (
	"context"
	"crypto/rand"
	"encoding/json"
	"os"
	"strings"
	"testing"
	"time"

	"nova.local/engine/internal/ping"
	"nova.local/engine/internal/telegram"
)

func TestTelegramPingValidation(t *testing.T) {
	request := []byte(`{"method":"TELEGRAM","tag":"guest","timeout":7}`)
	for _, profile := range []string{`{}`, `{"telegram":{"tag":"other"}}`, `{"telegram":{"tag":"guest"},"outbounds":[]}`, `{"telegram":{"tag":"guest","endpoint":"bad"}}`} {
		var r ping.Result
		if json.Unmarshal(NewPingRun().Measure(request, []byte(profile)), &r) != nil || r.Code != "profile" {
			t.Fatal("accepted invalid Telegram profile")
		}
	}
	var r ping.Result
	run := NewPingRun()
	run.Stop()
	if json.Unmarshal(run.Measure(request, nil), &r) != nil || r.Code != "cancelled" {
		t.Fatal("cancellation ignored")
	}
	invalid := []byte(`{"method":"TELEGRAM","tag":"guest","timeout":7,"url":"https://example.org"}`)
	if json.Unmarshal(NewPingRun().Measure(invalid, nil), &r) != nil || r.Code != "invalid" {
		t.Fatal("custom destination allowed")
	}
}

func TestTelegramPing(t *testing.T) {
	file := os.Getenv("NOVA_TG_SMOKE")
	if file == "" {
		t.Skip("requires owner-approved external test")
	}
	data, err := os.ReadFile(file)
	if err != nil {
		t.Fatal("no test endpoint")
	}
	endpoint := strings.TrimSpace(string(data))
	seed := make([]byte, 32)
	rand.Read(seed)
	profile, _ := json.Marshal(map[string]any{"telegram": map[string]any{"tag": "guest", "endpoint": endpoint, "seed": seed}})
	request := []byte(`{"method":"TELEGRAM","tag":"guest","timeout":7}`)
	var r ping.Result
	if json.Unmarshal(NewPingRun().Measure(request, profile), &r) != nil || r.Code != "ok" || r.Milliseconds < 1 {
		t.Fatal("Telegram ping failed", r.Code)
	}
	client, err := telegram.NewClient(endpoint, seed)
	if err != nil {
		t.Fatal("invalid endpoint")
	}
	ctx, cancel := context.WithTimeout(t.Context(), 10*time.Second)
	defer cancel()
	status, err := client.Query(ctx)
	if err != nil || status.Used == 0 || status.Used > 1024 {
		t.Fatal("unexpected usage")
	}
	reset := time.Unix(status.Reset, 0).UTC()
	if reset.Hour() != 21 || reset.Minute() != 0 || reset.Second() != 0 {
		t.Fatal("unexpected quota reset")
	}
	t.Log("Telegram response in ms", r.Milliseconds, "charged bytes", status.Used, "reset UTC", reset.Format("15:04"))
}
