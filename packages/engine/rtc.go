package engine

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/url"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/openlibrecommunity/olcrtc/pkg/olcrtc/client"
)

type rtcProfile struct {
	Provider, Room, Key, Tag string
	FPS, Batch               int
}

var (
	errRTCProfile = errors.New("invalid Nova RTC profile")
	errRTCJoin    = errors.New("RTC session unavailable")
	errRTCWait    = errors.New("RTC session timeout")
	roomPath      = regexp.MustCompile("^/[a-zA-Z0-9_-]{1,160}$")
	spaceHost     = regexp.MustCompile("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?[.]ktalk[.]ru$")
	mtsPath       = regexp.MustCompile("^/j/[0-9]{1,20}/[0-9]{1,20}(/session/[0-9]{1,20})?$")
	rtcInit       sync.Once
)

func (p rtcProfile) config() (client.Config, error) {
	var cfg client.Config
	if len(p.Key) != 64 || !tagFormat.MatchString(p.Tag) || p.FPS < 0 || p.FPS > 60 || p.Batch < 0 || p.Batch > 128 {
		return cfg, errRTCProfile
	}
	if _, err := hex.DecodeString(p.Key); err != nil {
		return cfg, errRTCProfile
	}
	u, err := url.Parse(p.Room)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Host == "" || u.Host != u.Hostname() || u.RawQuery != "" || u.Fragment != "" || u.RawPath != "" || len(p.Room) > 512 {
		return cfg, errRTCProfile
	}
	switch p.Provider {
	case "dion":
		if u.Host != "dion.vc" || !strings.HasPrefix(u.Path, "/event/") || !roomPath.MatchString(strings.TrimPrefix(u.Path, "/event")) {
			return cfg, errRTCProfile
		}
	case "mtslink":
		if u.Host != "my.mts-link.ru" || !mtsPath.MatchString(u.Path) {
			return cfg, errRTCProfile
		}
	case "ktalk":
		if !spaceHost.MatchString(u.Host) || !roomPath.MatchString(u.Path) || len(u.Path) < 4 || len(u.Path) > 65 {
			return cfg, errRTCProfile
		}
	case "jitsi":
		if !strings.Contains(u.Host, ".") || !roomPath.MatchString(u.Path) || net.ParseIP(u.Host) != nil {
			return cfg, errRTCProfile
		}
	default:
		return cfg, errRTCProfile
	}
	cfg.Provider = p.Provider
	cfg.RoomURL = p.Room
	cfg.KeyHex = p.Key
	cfg.LocalAddr = "127.0.0.1:0"
	cfg.SOCKSUser = rand.Text()
	cfg.SOCKSPass = rand.Text()
	cfg.UDPMaxFlows = 48
	cfg.Transport = "datachannel"
	if p.Provider == "dion" || p.Provider == "mtslink" {
		cfg.Transport = "vp8channel"
		cfg.TransportOptions = client.VP8Options{FPS: p.FPS, BatchSize: p.Batch}
	} else if p.FPS != 0 || p.Batch != 0 {
		return client.Config{}, errRTCProfile
	}
	return cfg, nil
}

// Xray only receives an authenticated loopback endpoint. No direct outbound
// is configured, even if the room disappears after startup.
func (p rtcProfile) outbound(cfg client.Config, addr string) ([]byte, error) {
	host, port, err := net.SplitHostPort(addr)
	n, e := strconv.Atoi(port)
	if err != nil || e != nil || host != "127.0.0.1" || n < 1 || n > 65535 || cfg.SOCKSUser == "" || cfg.SOCKSPass == "" {
		return nil, errRTCProfile
	}
	type object = map[string]any
	settings := object{"address": host, "port": n, "user": cfg.SOCKSUser, "pass": cfg.SOCKSPass}
	return json.Marshal(object{"log": object{"loglevel": "none"}, "outbounds": []object{{"tag": p.Tag, "protocol": "socks", "settings": settings}}})
}

func prepareOutbound(ctx context.Context, cancel context.CancelFunc, data []byte) ([]byte, error) {
	var request struct {
		RTC       *rtcProfile
		Outbounds json.RawMessage
	}
	if json.Unmarshal(data, &request) != nil {
		return nil, errors.New("invalid engine configuration")
	}
	if request.RTC == nil {
		return data, nil
	}
	if request.Outbounds != nil {
		return nil, errRTCProfile
	}
	cfg, err := request.RTC.config()
	if err != nil {
		return nil, err
	}
	rtcInit.Do(func() {
		client.UseConstrainedBuffers()
		// The upstream library logs connection metadata to the process logger.
		if runtime.GOOS == "ios" {
			log.SetOutput(io.Discard)
		}
	})
	ready := make(chan string, 1)
	session := client.New(cfg)
	go func() {
		defer cancel()
		_ = session.RunWithAddress(ctx, func(addr string) { ready <- addr })
	}()
	timer := time.NewTimer(23 * time.Second)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return nil, errRTCJoin
	case <-timer.C:
		return nil, errRTCWait
	case addr := <-ready:
		return request.RTC.outbound(cfg, addr)
	}
}
