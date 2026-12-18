//go:build novatrace

package control

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"sync/atomic"
	"testing"
	"time"

	"nova.local/engine/internal/ping"
)

func testPingPeer(t *testing.T, silent bool) (ping.Result, int32, time.Duration) {
	t.Helper()
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	var attempts atomic.Int32
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			attempts.Add(1)
			if silent {
				_ = c.SetReadDeadline(time.Now().Add(8 * time.Second))
				io.Copy(io.Discard, c)
			}
			c.Close()
		}
	}()
	profile := []byte(fmt.Sprintf(`{"outbounds":[{"tag":"chosen","protocol":"vless","settings":{"vnext":[{"address":"127.0.0.1","port":%d,"users":[{"id":"00000000-0000-4000-8000-000000000001","encryption":"none"}]}]},"streamSettings":{"network":"tcp","security":"tls","tlsSettings":{"serverName":"peer.invalid"}}}]}`, ln.Addr().(*net.TCPAddr).Port))
	request := []byte(`{"method":"GET","url":"https://ping.invalid/generate_204","tag":"chosen","mode":"Default","timeout":5}`)
	var r ping.Result
	start := time.Now()
	if json.Unmarshal(NewPingRun().Measure(request, profile), &r) != nil || r.Milliseconds != 0 {
		t.Fatalf("wrong result: %+v", r)
	}
	return r, attempts.Load(), time.Since(start)
}

// A local server terminates TLS immediately. Measure actual Xray dials,
// not the number of HTTP requests made by the Go transport.
func TestPingDialRetries(t *testing.T) {
	r, attempts, elapsed := testPingPeer(t, false)
	t.Logf("GET on TLS failure: %d dials in %s", attempts, elapsed.Round(time.Millisecond))
	if r.Code != "failed" || attempts != 2 {
		t.Fatalf("expected one retry of the failed transport: %+v", r)
	}
}

func TestPingSilentPeer(t *testing.T) {
	r, attempts, elapsed := testPingPeer(t, true)
	t.Logf("GET on silent peer: %d dials in %s", attempts, elapsed.Round(time.Millisecond))
	if r.Code != "timeout" || attempts != 1 || elapsed < 4900*time.Millisecond || elapsed > 6500*time.Millisecond {
		t.Fatalf("expected one shared timeout: %+v", r)
	}
}
