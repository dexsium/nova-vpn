package engine

import (
	"bytes"
	"fmt"
	"io"
	"net"
	"strings"
	"testing"
	"time"

	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/core"
)

const rtcTestTag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"

func TestRTCProfiles(t *testing.T) {
	for name, room := range map[string]string{
		"dion":    "https://dion.vc/event/aaa-bbb-ccc",
		"mtslink": "https://my.mts-link.ru/j/111/222",
		"ktalk":   "https://example.ktalk.ru/test",
		"jitsi":   "https://meet.example.org/test",
	} {
		p := rtcProfile{Provider: name, Room: room, Tag: rtcTestTag, Key: strings.Repeat("a", 64)}
		cfg, err := p.config()
		if err != nil || cfg.Provider != name || cfg.RoomURL != room || cfg.LocalAddr != "127.0.0.1:0" || cfg.SOCKSPass == "" || cfg.DirectRules != "" {
			t.Fatal(name)
		}
		if _, err = p.outbound(cfg, "0.0.0.0:9000"); err == nil {
			t.Fatal("nonlocal proxy")
		}
		data, err := p.outbound(cfg, "127.0.0.1:12345")
		if err != nil || bytes.Contains(data, []byte(p.Key)) || bytes.Contains(data, []byte(p.Room)) || bytes.Contains(data, []byte("freedom")) {
			t.Fatal("outbound isolation")
		}
		p.Key = "wrong"
		if _, err = p.config(); err == nil {
			t.Fatal("accepted invalid key")
		}
	}
	if tunnel, err := Start([]byte(`{"RTC":{"Provider":"dion"},"outbounds":[{"protocol":"freedom"}]}`)); err == nil {
		tunnel.Stop()
		t.Fatal("accepted mixed configuration")
	}
}

// Exercise the authenticated boundary used by the RTC client, without a public room.
func TestRTCLocalBridge(t *testing.T) {
	p := rtcProfile{Provider: "jitsi", Room: "https://meet.example.org/test", Tag: rtcTestTag, Key: strings.Repeat("b", 64)}
	cfg, err := p.config()
	if err != nil {
		t.Fatal(err)
	}
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	go func() {
		c, e := listener.Accept()
		if e != nil {
			return
		}
		defer c.Close()
		c.SetDeadline(time.Now().Add(5 * time.Second))
		io.Copy(c, c)
	}()
	tmp, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := tmp.Addr()
	tmp.Close()
	inbound := fmt.Sprintf(`{"log":{"loglevel":"none"},"inbounds":[{"listen":"127.0.0.1","port":%d,"protocol":"socks","settings":{"auth":"password","accounts":[{"user":%q,"pass":%q}]}}],"outbounds":[{"protocol":"freedom"}]}`, addr.(*net.TCPAddr).Port, cfg.SOCKSUser, cfg.SOCKSPass)
	proxy, err := core.StartInstance("json", []byte(inbound))
	if err != nil {
		t.Fatal(err)
	}
	defer proxy.Close()
	data, err := p.outbound(cfg, addr.String())
	if err != nil {
		t.Fatal(err)
	}
	tunnel, err := Start(data)
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Stop()
	c, err := core.Dial(tunnel.ctx, tunnel.core, xnet.TCPDestination(xnet.LocalHostIP, xnet.Port(listener.Addr().(*net.TCPAddr).Port)))
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	timer := time.AfterFunc(6*time.Second, func() { c.Close() })
	defer timer.Stop()
	message := []byte("local bridge")
	if _, err = c.Write(message); err != nil {
		t.Fatal(err)
	}
	got := make([]byte, len(message))
	if _, err = io.ReadFull(c, got); err != nil || !bytes.Equal(got, message) {
		t.Fatal("bridge failed", err)
	}
}
