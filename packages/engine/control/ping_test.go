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

	"github.com/xtls/xray-core/core"
	"github.com/xtls/xray-core/features/outbound"
	"nova.local/engine/internal/ping"
)

// A local VLESS peer sends the test to a loopback server. The URL itself
// cannot resolve, so a direct client cannot satisfy the assertion.
func TestPingThroughSelectedProfile(t *testing.T) {
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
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

	// Match the two simultaneous tasks used for a subscription.
	plain := bytes.Replace(profile, []byte(`"enabled":"invalid"`), []byte(`"enabled":false`), 1)
	results := make(chan []byte, 2)
	for range 2 {
		go func() { results <- NewPingRun().Measure(request, plain) }()
	}
	for range 2 {
		if json.Unmarshal(<-results, &r) != nil || r.Code != "ok" {
			t.Errorf("concurrent VLESS ping failed: %+v", r)
		}
	}
	if hits.Load() != 6 {
		t.Fatal("missing parallel requests")
	}
	multiplexed := bytes.Replace(profile, []byte(`"enabled":"invalid"`), []byte(`"enabled":true`), 1)
	useProfile := bytes.Replace(request, []byte(`"disableMux":true`), []byte(`"disableMux":false`), 1)
	if json.Unmarshal(NewPingRun().Measure(useProfile, multiplexed), &r) != nil || r.Code != "ok" || hits.Load() != 8 {
		t.Fatalf("multiplexed ping failed: %+v", r)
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
