package engine

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"nova.local/engine/internal/ping"
)

func TestRunningPing(t *testing.T) {
	const tag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"
	const id = "12345678-ABCD-4321-ABCD-123456789ABC"
	var hits atomic.Int32
	waiting := make(chan struct{}, 2)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		if r.Method != "HEAD" || r.Host != "ping.invalid" {
			t.Error("wrong request")
		}
		if r.URL.Path == "/wait" {
			waiting <- struct{}{}
			select {
			case <-r.Context().Done():
			case <-time.After(4 * time.Second):
			}
			return
		}
		w.WriteHeader(204)
	}))
	defer srv.Close()
	config := fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"blackhole","tag":"drop"},{"protocol":"freedom","tag":%q,"settings":{"redirect":%q}}]}`, tag, srv.Listener.Addr().String())
	tunnel, err := Start([]byte(config))
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Stop()
	call := func(target, path string) ping.Result {
		data, _ := json.Marshal(ping.Options{Tag: target, URL: "http://ping.invalid" + path, Timeout: 5, Method: "HEAD", Mode: "Double"})
		var r ping.Result
		if json.Unmarshal(tunnel.ServerPing(id, data), &r) != nil {
			t.Error("bad response")
		}
		return r
	}
	if r := call("nova-00000000-0000-0000-0000-000000000000", "/"); r.Code != "profile" || hits.Load() != 0 {
		t.Fatal("stale tag accepted")
	}
	if r := call(tag, "/generate_204"); r.Code != "ok" || r.Status != 204 || hits.Load() != 2 {
		t.Fatalf("incorrect active test %+v", r)
	}
	reply := make(chan ping.Result, 1)
	go func() { reply <- call(tag, "/wait") }()
	select {
	case <-waiting:
	case <-time.After(2 * time.Second):
		t.Fatal("no request")
	}
	tunnel.StopPing(id)
	select {
	case r := <-reply:
		if r.Code != "cancelled" || hits.Load() != 3 {
			t.Fatalf("cancel failed %+v", r)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("ping did not cancel")
	}
	if r := call(tag, "/generate_204"); r.Code != "ok" || hits.Load() != 5 {
		t.Fatal("ping cancellation closed the tunnel")
	}
}
