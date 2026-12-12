// Package agentlink sends bounded, authenticated diagnostic requests to a paired VPS.
package agentlink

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
	"net/http/httptrace"
	"regexp"
	"sync/atomic"
	"time"
)

type Request struct {
	IP                string
	Certificate       []byte
	Token, Path, Verb string
	Body              map[string]string
}

type Reply struct {
	Stage     string
	Status    int
	TLS       bool
	FirstByte bool
	TimedOut  bool
	Body      json.RawMessage
}

var routes = regexp.MustCompile("^(GET sessions/[0-9A-Fa-f-]{36}/events|POST (sessions|probe|pair)|DELETE device)$")
var hex = regexp.MustCompile("^[0-9a-f]{64}$")

func Do(ctx context.Context, payload []byte, dial func(context.Context, string, string) (net.Conn, error)) []byte {
	var v Request
	res := Reply{Stage: "profile"}
	finish := func() []byte { out, _ := json.Marshal(res); return out }
	if len(payload) > 8192 || json.Unmarshal(payload, &v) != nil || !routes.MatchString(v.Verb+" "+v.Path) {
		return finish()
	}
	if v.Path == "pair" {
		if v.Token != "" || !hex.MatchString(v.Body["secret"]) {
			return finish()
		}
	} else if !hex.MatchString(v.Token) {
		return finish()
	}
	ip := net.ParseIP(v.IP)
	if ip == nil || ip.To4() == nil || !ip.IsGlobalUnicast() || ip.String() != v.IP {
		return finish()
	}
	cert, err := x509.ParseCertificate(v.Certificate)
	if err != nil || cert.IsCA || cert.VerifyHostname(v.IP) != nil {
		return finish()
	}
	roots := x509.NewCertPool()
	roots.AddCert(cert)
	transport := &http.Transport{DisableKeepAlives: true, DisableCompression: true, DialContext: dial, MaxResponseHeaderBytes: 8192,
		TLSClientConfig: &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS13, VerifyConnection: func(s tls.ConnectionState) error {
			if len(s.PeerCertificates) != 1 || !cert.Equal(s.PeerCertificates[0]) {
				return errors.New("certificate mismatch")
			}
			return nil
		}}}
	client := http.Client{Transport: transport, Timeout: 12 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	defer transport.CloseIdleConnections()
	var tlsStart, tlsOK, first atomic.Bool
	trace := &httptrace.ClientTrace{TLSHandshakeStart: func() { tlsStart.Store(true) }, TLSHandshakeDone: func(_ tls.ConnectionState, e error) { tlsOK.Store(e == nil) }, GotFirstResponseByte: func() { first.Store(true) }}
	body, _ := json.Marshal(v.Body)
	if v.Verb != "POST" {
		body = nil
	}
	req, err := http.NewRequestWithContext(httptrace.WithClientTrace(ctx, trace), v.Verb, "https://"+v.IP+":17892/nova-diagnostics/v1/"+v.Path, bytes.NewReader(body))
	if err != nil {
		return finish()
	}
	if v.Token != "" {
		req.Header.Set("Authorization", "Bearer "+v.Token)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("User-Agent", "NovaVPN")
	response, err := client.Do(req)
	res.TLS = tlsOK.Load()
	res.FirstByte = first.Load()
	if err != nil {
		res.Stage = "connect"
		if tlsStart.Load() {
			res.Stage = "tls"
		}
		if res.TLS {
			res.Stage = "response"
		}
		res.TimedOut = errors.Is(err, context.DeadlineExceeded)
		return finish()
	}
	defer response.Body.Close()
	res.Status = response.StatusCode
	res.Stage = "http"
	if res.Status != 200 {
		return finish()
	}
	raw, err := io.ReadAll(io.LimitReader(response.Body, 65537))
	if err != nil || len(raw) > 65536 || !json.Valid(raw) {
		res.Stage = "response"
		return finish()
	}
	res.Body = raw
	res.Stage = "ok"
	return finish()
}
