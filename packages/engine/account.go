package engine

import (
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"time"

	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/session"
	"github.com/xtls/xray-core/core"
)

type accountRequest struct {
	URL, Method, Tag string
	Headers          map[string]string
	Body             []byte
}
type accountReply struct {
	Status int
	Body   []byte
	Error  string
}

// AccountHTTP serves Nova's own HTTPS account API on Android. The app UID is
// excluded from VpnService to keep the core's physical sockets out of TUN;
// its account requests must therefore explicitly use the selected outbound.
// Redirects, arbitrary HTTP paths and replay of writes are not supported.
func (t *Tunnel) AccountHTTP(data []byte) []byte { return t.accountHTTP(data, nil) }
func (t *Tunnel) accountHTTP(data []byte, roots *x509.CertPool) []byte {
	result := accountReply{Error: "profile"}
	var req accountRequest
	if len(data) <= 6<<20 && json.Unmarshal(data, &req) == nil && t.hasOutbound(req.Tag) {
		ctx, cancel := context.WithTimeout(t.ctx, 30*time.Second)
		defer cancel()
		result = sendAccount(ctx, req, func(_ context.Context, network, address string) (net.Conn, error) {
			// Use the request lifetime, not net/http's short dial context.
			if t.nova != nil {
				return t.nova.Dial(ctx, network, address)
			}
			host, port, e := net.SplitHostPort(address)
			if e != nil || port != "443" {
				return nil, errors.New("invalid account destination")
			}
			forced := session.SetForcedOutboundTagToContext(ctx, req.Tag)
			return core.Dial(forced, t.core, xnet.TCPDestination(xnet.ParseAddress(host), 443))
		}, roots)
	}
	out, _ := json.Marshal(result)
	return out
}

func sendAccount(ctx context.Context, in accountRequest, dial func(context.Context, string, string) (net.Conn, error), roots *x509.CertPool) (out accountReply) {
	out.Error = "invalid"
	u, e := url.Parse(in.URL)
	if e != nil || u.Scheme != "https" || u.User != nil || u.Fragment != "" || u.Hostname() == "" || len(in.URL) > 8192 || strings.Contains(u.Path, "..") || strings.Contains(u.Path, "\\") || u.Port() != "" && u.Port() != "443" || !strings.HasPrefix(u.Path, "/api/cabinet/") || len(in.Body) > 4<<20 {
		return
	}
	switch in.Method {
	case "GET", "POST", "PUT", "PATCH", "DELETE":
	default:
		return
	}
	r, e := http.NewRequestWithContext(ctx, in.Method, u.String(), bytes.NewReader(in.Body))
	if e != nil {
		return
	}
	for k, v := range in.Headers {
		switch http.CanonicalHeaderKey(k) {
		case "Authorization", "Accept", "Content-Type", "User-Agent":
		default:
			return
		}
		if strings.ContainsAny(v, "\r\n") || len(v) > 16384 {
			return
		}
		r.Header.Set(k, v)
	}
	tr := &http.Transport{Proxy: nil, DialContext: dial, DisableKeepAlives: true, MaxResponseHeaderBytes: 32768, TLSHandshakeTimeout: 12 * time.Second, TLSClientConfig: &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12}}
	defer tr.CloseIdleConnections()
	client := http.Client{Transport: tr, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	response, e := client.Do(r)
	if e != nil {
		out.Error = safeCode(e)
		if ctx.Err() == context.DeadlineExceeded {
			out.Error = "timeout"
		}
		return
	}
	defer response.Body.Close()
	out.Status = response.StatusCode
	out.Body, e = io.ReadAll(io.LimitReader(response.Body, (4<<20)+1))
	if e != nil {
		out.Error = safeCode(e)
		out.Body = nil
		return
	}
	if len(out.Body) > 4<<20 {
		out.Error = "large"
		out.Body = nil
		return
	}
	out.Error = ""
	return
}
