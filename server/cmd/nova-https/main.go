// HTTPS entry for one local Nova agent. No arbitrary forwarding or remote administration.
package main

import (
	"bytes"
	"crypto/tls"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"
)

var routes = regexp.MustCompile("^(GET /healthz|GET /v1/sessions/[0-9A-Fa-f-]{36}/events|POST /v1/(sessions|probe|pair)|DELETE /v1/device)$")
var local = &http.Client{Timeout: 9 * time.Second, Transport: &http.Transport{MaxConnsPerHost: 16, IdleConnTimeout: 15 * time.Second, MaxResponseHeaderBytes: 8192}, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
var active = make(chan struct{}, 32)

func serve(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Connection", "close")
	p, ok := strings.CutPrefix(r.URL.Path, "/nova-diagnostics")
	window := observationPath.FindStringSubmatch(r.Method + " " + p)
	if !ok || (window == nil && !routes.MatchString(r.Method+" "+p)) || r.RequestURI != r.URL.Path {
		w.WriteHeader(404)
		return
	}
	select {
	case active <- struct{}{}:
		defer func() { <-active }()
	default:
		w.WriteHeader(503)
		return
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 2048))
	if err != nil {
		w.WriteHeader(413)
		return
	}
	if window != nil {
		p = "/v1/observations/" + window[1]
	}
	req, err := http.NewRequestWithContext(r.Context(), r.Method, "http://127.0.0.1:17891"+p, bytes.NewReader(data))
	if err != nil {
		w.WriteHeader(400)
		return
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", r.Header.Get("Authorization"))
	resp, err := local.Do(req)
	if err != nil {
		w.WriteHeader(502)
		return
	}
	defer resp.Body.Close()
	b, err := io.ReadAll(io.LimitReader(resp.Body, 65537))
	if err != nil || len(b) > 65536 {
		w.WriteHeader(502)
		return
	}
	if window != nil && resp.StatusCode == 200 {
		b, err = ingress.report(b, window[2], window[3], time.Now().Unix())
		if err != nil {
			w.WriteHeader(400)
			return
		}
	}
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Content-Length", strconv.Itoa(len(b)))
	w.WriteHeader(resp.StatusCode)
	w.Write(b)
}

func main() {
	ip := net.ParseIP(os.Getenv("NOVA_IP"))
	if ip == nil || ip.To4() == nil || !ip.IsGlobalUnicast() {
		log.Fatal("invalid listen IP")
	}
	server := http.Server{Addr: net.JoinHostPort(ip.String(), "17892"), Handler: http.HandlerFunc(serve), ReadTimeout: 6 * time.Second, WriteTimeout: 12 * time.Second, IdleTimeout: 10 * time.Second, MaxHeaderBytes: 4096, ErrorLog: log.New(io.Discard, "", 0), TLSConfig: &tls.Config{MinVersion: tls.VersionTLS13}}
	ingress.install(&server)
	log.Fatal(server.ListenAndServeTLS("leaf.pem", "leaf.key"))
}
