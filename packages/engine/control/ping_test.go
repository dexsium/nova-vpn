package control

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/xtls/xray-core/core"
	"github.com/xtls/xray-core/features/outbound"
	"nova.local/engine/internal/ping"
)

// A local VLESS peer sends the test to a loopback server. The URL itself
// cannot resolve, so a direct client cannot satisfy the assertion.
func TestPingThroughSelectedProfile(t *testing.T) {
	var hits atomic.Int32
	arrived := make(chan struct{}, 2)
	release := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.RequestURI == "/hold" {
			arrived <- struct{}{}
			select {
			case <-r.Context().Done():
			case <-release:
				w.WriteHeader(204)
			case <-time.After(5 * time.Second):
				w.WriteHeader(504)
			}
			return
		}
		hits.Add(1)
		if r.Host != "ping.invalid" || r.Method != "GET" || r.RequestURI != "/generate_204" {
			t.Error("wrong request")
		}
		w.WriteHeader(204)
	}))
	defer srv.Close()

	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	port := ln.Addr().(*net.TCPAddr).Port
	ln.Close()
	const user = "00000000-0000-4000-8000-000000000001"
	server, err := core.StartInstance("json", []byte(fmt.Sprintf(`{
        "log":{"loglevel":"none"},
        "inbounds":[{"listen":"127.0.0.1","port":%d,"protocol":"vless","settings":{"clients":[{"id":%q}],"decryption":"none"}}],
        "outbounds":[{"protocol":"freedom","settings":{"redirect":%q}}]
    }`, port, user, srv.Listener.Addr().String())))
	if err != nil {
		t.Fatal(err)
	}
	defer server.Close()

	request := []byte(`{"method":"GET","url":"http://ping.invalid/generate_204","tag":"chosen","mode":"Keepalive","timeout":7,"disableMux":true}`)
	// Deliberately invalid mux must be removed for this test only.
	profile := []byte(fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[
        {"tag":"chosen","protocol":"vless","settings":{"vnext":[{"address":"127.0.0.1","port":%d,"users":[{"id":%q,"encryption":"none"}]}]},
        "streamSettings":{"network":"tcp","security":"none"},"mux":{"enabled":"invalid"}}]}`, port, user))
	var r ping.Result
	if json.Unmarshal(NewPingRun().Measure(request, profile), &r) != nil || r.Code != "ok" || r.Status != 204 || hits.Load() != 2 {
		t.Fatalf("VLESS result=%+v hits=%d", r, hits.Load())
	}
	opts := ping.Options{Method: "GET", URL: "http://ping.invalid/generate_204", Tag: "chosen", Mode: "Default", Timeout: 5}
	if measureProxy(t.Context(), opts, profile).Code != "profile" {
		t.Fatal("mux removed without request")
	}
	opts.DisableMux = true
	opts.Tag = "other"
	if measureProxy(t.Context(), opts, profile).Code != "profile" {
		t.Fatal("wrong node accepted")
	}
	if measureProxy(t.Context(), opts, []byte(`{"outbounds":[{"tag":"other","protocol":"freedom"}]}`)).Code != "profile" {
		t.Fatal("direct fallback accepted")
	}
	p := NewPingRun()
	p.Stop()
	if json.Unmarshal(p.Measure(request, profile), &r) != nil || r.Code != "cancelled" || hits.Load() != 2 {
		t.Fatal("cancelled run or invalid input reached the server")
	}

	// Exercise the full concurrency limit, including an individual check.
	plain := bytes.Replace(profile, []byte(`"enabled":"invalid"`), []byte(`"enabled":false`), 1)
	const parallel = 6
	results := make(chan []byte, parallel)
	for range parallel {
		go func() { results <- NewPingRun().Measure(request, plain) }()
	}
	for range parallel {
		if json.Unmarshal(<-results, &r) != nil || r.Code != "ok" {
			t.Errorf("concurrent VLESS ping failed: %+v", r)
		}
	}
	if hits.Load() != 2+2*parallel {
		t.Fatal("missing parallel requests")
	}
	multiplexed := bytes.Replace(profile, []byte(`"enabled":"invalid"`), []byte(`"enabled":true`), 1)
	useProfile := bytes.Replace(request, []byte(`"disableMux":true`), []byte(`"disableMux":false`), 1)
	if json.Unmarshal(NewPingRun().Measure(useProfile, multiplexed), &r) != nil || r.Code != "ok" || hits.Load() != 4+2*parallel {
		t.Fatalf("multiplexed ping failed: %+v", r)
	}
	// Both requests must reach the peer before either one completes.
	// Stopping one row must leave the other outbound alive.
	held := bytes.Replace(request, []byte("Keepalive"), []byte("Default"), 1)
	held = bytes.Replace(held, []byte("/generate_204"), []byte("/hold"), 1)
	first, second := NewPingRun(), NewPingRun()
	defer first.Stop()
	defer second.Stop()
	cancelled, completed := make(chan []byte, 1), make(chan []byte, 1)
	go func() { cancelled <- first.Measure(held, plain) }()
	go func() { completed <- second.Measure(held, plain) }()
	for range 2 {
		select {
		case <-arrived:
		case <-time.After(4 * time.Second):
			t.Fatal("parallel pings blocked one another")
		}
	}
	first.Stop()
	if json.Unmarshal(<-cancelled, &r) != nil || r.Code != "cancelled" {
		t.Fatal("could not cancel just the first row")
	}
	close(release)
	if json.Unmarshal(<-completed, &r) != nil || r.Code != "ok" || r.Status != 204 {
		t.Fatal("other row lost its outbound")
	}
	instance, err := pingCore()
	if err != nil {
		t.Fatal(err)
	}
	handlers := instance.GetFeature(outbound.ManagerType()).(outbound.Manager).ListHandlers(t.Context())
	if len(handlers) != 1 || handlers[0].Tag() != "drop" {
		t.Fatal("temporary handler left behind")
	}
}

func TestICMPValidation(t *testing.T) {
	var r ping.Result
	invalid := []byte(`{"method":"ICMP","host":"0.0.0.0","port":443}`)
	if json.Unmarshal(NewPingRun().Measure(invalid, nil), &r) != nil || r.Code != "invalid" || r.Milliseconds != 0 {
		t.Fatal("invalid address registered a ping")
	}
}
