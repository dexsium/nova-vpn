// Package ping measures a user-initiated URL test over a particular outbound.
// It does not participate in tunnel health checks or routing decisions.
package ping

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"time"

	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/session"
	"github.com/xtls/xray-core/core"
)

type Options struct {
	Method, Mode, URL, Tag string
	DisableMux             bool
	Timeout                int
}

type Result struct {
	Code         string
	Milliseconds int64
	Status       int
}

func (r Result) JSON() []byte {
	data, _ := json.Marshal(r)
	return data
}

func (o Options) Valid() bool {
	if (o.Method != "GET" && o.Method != "HEAD") ||
		(o.Mode != "Default" && o.Mode != "Double" && o.Mode != "Keepalive") ||
		o.Timeout < 5 || o.Timeout > 15 || len(o.URL) > 2048 {
		return false
	}
	u, err := url.ParseRequestURI(o.URL)
	if err != nil || (u.Scheme != "https" && u.Scheme != "http") ||
		u.User != nil || u.Hostname() == "" || u.Fragment != "" {
		return false
	}
	if port := u.Port(); port != "" {
		n, err := strconv.ParseUint(port, 10, 16)
		if err != nil || n == 0 {
			return false
		}
	}
	return true
}

type Dial func(context.Context, string, string) (net.Conn, error)

// The pinned Xray copy calls this only while opening a server connection
// for this ping. Retry one transient failure without repeating the GET or
// sleeping after the last attempt. Both dials share the probe deadline.
func retryPingDial(ctx context.Context, dial func() error) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	if err := dial(); err == nil {
		return nil
	}
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-time.After(100 * time.Millisecond):
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	return dial()
}

func Xray(instance *core.Instance, tag string) Dial {
	return func(ctx context.Context, network, address string) (net.Conn, error) {
		dest, err := xnet.ParseDestination("tcp:" + address)
		if err != nil || network != "tcp" || tag == "" {
			return nil, errors.New("invalid ping destination")
		}
		ctx = context.WithValue(ctx, struct{ NovaPingRetry int }{1}, retryPingDial)
		return core.Dial(session.SetForcedOutboundTagToContext(ctx, tag), instance, dest)
	}
}

func (o Options) Measure(ctx context.Context, dial Dial) Result {
	return o.measure(ctx, dial, nil)
}

func (o Options) measure(ctx context.Context, dial Dial, roots *x509.CertPool) Result {
	if !o.Valid() || dial == nil {
		return Result{Code: "invalid"}
	}
	// All samples share one deadline. The HTTP transport cancels the dial
	// context on socket handoff, so keep streams tied to the whole test instead.
	tr := &http.Transport{
		DialContext: func(_ context.Context, network, address string) (net.Conn, error) {
			if ctx.Err() != nil {
				return nil, ctx.Err()
			}
			return dial(ctx, network, address)
		},
		TLSClientConfig:     &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12},
		TLSHandshakeTimeout: time.Duration(o.Timeout) * time.Second,
		DisableCompression:  true, DisableKeepAlives: o.Mode != "Keepalive",
		MaxResponseHeaderBytes: 16 << 10, MaxIdleConnsPerHost: 1,
	}
	defer tr.CloseIdleConnections()
	best := Result{Code: "failed"}
	samples := 1
	if o.Mode != "Default" {
		samples = 2
	}
	for i := 0; i < samples && ctx.Err() == nil; i++ {
		r := o.sample(ctx, tr)
		if best.Code != "ok" || (r.Code == "ok" && r.Milliseconds < best.Milliseconds) {
			best = r
		}
	}
	if errors.Is(ctx.Err(), context.Canceled) {
		return Result{Code: "cancelled"}
	}
	if best.Code != "ok" && ctx.Err() != nil {
		return Result{Code: "timeout"}
	}
	return best
}

func (o Options) sample(ctx context.Context, tr *http.Transport) Result {
	req, err := http.NewRequestWithContext(ctx, o.Method, o.URL, nil)
	if err != nil {
		return Result{Code: "invalid"}
	}
	req.Header.Set("Cache-Control", "no-store")
	req.Header.Set("User-Agent", "NovaVPN")
	start := time.Now()
	// RoundTrip never follows redirects and never uses a system proxy.
	resp, err := tr.RoundTrip(req)
	if err != nil {
		var ne net.Error
		if errors.As(err, &ne) && ne.Timeout() {
			return Result{Code: "timeout"}
		}
		return Result{Code: "failed"}
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 ||
		(req.URL.Path == "/generate_204" && resp.StatusCode != 204) {
		return Result{Code: "http", Status: resp.StatusCode}
	}
	// Read through EOF for reuse and reject truncated/oversized control replies.
	const maxBody = 256 << 10
	n, err := io.Copy(io.Discard, io.LimitReader(resp.Body, maxBody+1))
	if err != nil || ctx.Err() != nil {
		return Result{Code: "failed"}
	}
	if n > maxBody {
		return Result{Code: "large"}
	}
	return Result{Code: "ok", Milliseconds: max(1, time.Since(start).Round(time.Millisecond).Milliseconds()), Status: resp.StatusCode}
}
