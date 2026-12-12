//go:build novatrace

package engine

import (
	"encoding/json"
	"fmt"
	"net"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestDialTraceNodeTLS(t *testing.T) {
	l, e := net.Listen("tcp4", "127.0.0.1:0")
	if e != nil {
		t.Fatal(e)
	}
	defer l.Close()
	var hits atomic.Int32
	go func() {
		for {
			c, e := l.Accept()
			if e != nil {
				return
			}
			c.SetDeadline(time.Now().Add(4 * time.Second))
			buf := make([]byte, 4096)
			if n, err := c.Read(buf); n > 0 && err == nil && buf[0] == 22 {
				hits.Add(1)
			}
			c.Close()
		}
	}()
	const tag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"
	for _, security := range []string{"tls", "reality"} {
		settings := "{}"
		if security == "reality" {
			settings = `{"serverName":"example.org","fingerprint":"chrome","publicKey":"CQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA","shortId":"01"}`
		}
		config := fmt.Sprintf(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"vless","tag":%q,"streamSettings":{"network":"tcp","security":%q,"%sSettings":%s},"settings":{"vnext":[{"address":"127.0.0.1","port":%d,"users":[{"id":"00000000-0000-4000-8000-000000000001","encryption":"none"}]}]}}]}`, tag, security, security, settings, l.Addr().(*net.TCPAddr).Port)
		ctrl, err := Start([]byte(config))
		if err != nil {
			t.Fatal(err)
		}
		before := hits.Load()
		raw := ctrl.CheckOutbound(tag)
		ctrl.Stop()
		var r outboundResult
		if json.Unmarshal(raw, &r) != nil || strings.Contains(string(raw), "127.0.0.1") || r.Stage != "node."+security || len(r.Steps) != 15 || hits.Load()-before != 5 {
			t.Fatalf("trace %s hits %d", raw, hits.Load()-before)
		}
		for i, s := range r.Steps {
			if s.Attempt != 1+i/3 || (s.Code == "ok") != (s.Stage == "tcp") {
				t.Fatal(s)
			}
		}
	}
}
