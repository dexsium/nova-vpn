package engine

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"net/http/httptrace"
	"regexp"
	"sync/atomic"
	"time"

	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/session"
	"github.com/xtls/xray-core/core"
	"github.com/xtls/xray-core/features/outbound"
)

const controlHost = "cp.cloudflare.com"

var tagFormat = regexp.MustCompile("^nova-[A-F0-9]{8}-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{4}-[A-F0-9]{12}$")

type outboundResult struct {
	Stage, Tag string
	Status     int
	HTTPSMS    int64
	Steps      []dialStep
	Code       string
}

// CheckOutbound has no client-provided destination, credentials, DNS resolver or direct fallback.
func (t *Tunnel) CheckOutbound(tag string) []byte {
	r := t.checkOutbound(tag, nil)
	data, _ := json.Marshal(r)
	return data
}

func (t *Tunnel) hasOutbound(tag string) bool {
	if t.telegram != nil {
		return false
	}
	if !tagFormat.MatchString(tag) || t.ctx.Err() != nil {
		return false
	}
	if t.nova != nil {
		return tag == t.tag
	}
	manager, ok := t.core.GetFeature(outbound.ManagerType()).(outbound.Manager)
	if !ok {
		return false
	}
	handler := manager.GetHandler(tag)
	return handler != nil && handler.Tag() == tag
}

func (t *Tunnel) checkOutbound(tag string, roots *x509.CertPool) (r outboundResult) {
	if !t.hasOutbound(tag) {
		return outboundResult{Stage: "selection"}
	}
	replyFlag := t.replyFlag(t.generation())
	ctx, cancel := context.WithTimeout(t.ctx, 12*time.Second)
	defer cancel()
	r = t.checkSite(ctx, tag, controlHost, roots)
	if r.Stage == "ok" && replyFlag != nil {
		replyFlag.Store(true)
	}
	return r
}

func (t *Tunnel) checkSite(ctx context.Context, tag, host string, roots *x509.CertPool) (r outboundResult) {
	r.Stage = "selection"
	tracer := &dialTrace{start: time.Now()}
	ctx = context.WithValue(ctx, struct{ NovaXrayTrace int }{1}, tracer.observe)
	defer func() { tracer.finish(&r) }()
	var started, verified, dispatched atomic.Bool
	trace := &httptrace.ClientTrace{
		TLSHandshakeStart: func() { started.Store(true) },
		TLSHandshakeDone:  func(s tls.ConnectionState, e error) { verified.Store(e == nil && len(s.VerifiedChains) > 0) },
	}
	tr := &http.Transport{DisableCompression: true, DisableKeepAlives: true, MaxResponseHeaderBytes: 16384,
		TLSClientConfig:     &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12, ServerName: host},
		TLSHandshakeTimeout: 12 * time.Second,
		DialContext: func(_ context.Context, network, address string) (net.Conn, error) {
			if address != host+":443" || network != "tcp" {
				return nil, errors.New("invalid control destination")
			}
			// net/http cancels its dial context as soon as the connection is assigned.
			// Keep Xray's stream alive for the lifetime of the request instead.
			var c net.Conn
			var err error
			if t.nova != nil {
				c, err = t.nova.Dial(ctx, network, address)
			} else {
				forced := session.SetForcedOutboundTagToContext(ctx, tag)
				c, err = core.Dial(forced, t.core, xnet.TCPDestination(xnet.DomainAddress(host), 443))
			}
			if err == nil {
				dispatched.Store(true)
			}
			return c, err
		}}
	defer tr.CloseIdleConnections()
	client := http.Client{Transport: tr, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	req, err := http.NewRequestWithContext(httptrace.WithClientTrace(ctx, trace), "GET", "https://"+host+"/generate_204", nil)
	if err != nil {
		return r
	}
	req.Header.Set("Cache-Control", "no-store")
	req.Header.Set("User-Agent", "NovaVPN")
	start := time.Now()
	response, err := client.Do(req)
	elapsed := time.Since(start)
	if err != nil {
		r.Code = safeCode(err)
		switch {
		case ctx.Err() != nil:
			r.Stage = "timeout"
		case verified.Load():
			r.Stage = "response"
		case started.Load():
			r.Stage = "tls"
		default:
			r.Stage = "dispatch"
		}
		return r
	}
	defer response.Body.Close()
	r.Status = response.StatusCode
	r.Stage = "http"
	if r.Status == 204 && dispatched.Load() && verified.Load() && response.TLS != nil && ctx.Err() == nil {
		r.Stage = "ok"
		r.Tag = tag
		r.HTTPSMS = max(1, elapsed.Round(time.Millisecond).Milliseconds())
	}
	return r
}
