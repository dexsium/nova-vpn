package telegram

import (
	"bufio"
	"context"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Device-local proxy. Only signed service roots enter the free relay.
// Everything else (including banking apps) uses a physical socket on device.
// It never sends those names or bytes to the remote gateway.
type Proxy struct {
	listener  net.Listener
	server    *http.Server
	mu        sync.Mutex
	conns     map[net.Conn]bool
	closed    bool
	transport *http.Transport
}

func StartProxy(ctx context.Context, services Services, relay, direct func(context.Context, string, string) (net.Conn, error)) (*Proxy, error) {
	if !services.Valid() || len(services) == 0 {
		return nil, ErrDenied
	}
	ln, e := net.Listen("tcp4", "127.0.0.1:0")
	if e != nil {
		return nil, e
	}
	p := &Proxy{listener: ln, conns: map[net.Conn]bool{}}
	p.transport = &http.Transport{Proxy: nil, DialContext: direct, MaxIdleConns: 8, IdleConnTimeout: 30 * time.Second, ResponseHeaderTimeout: 15 * time.Second}
	p.server = &http.Server{ReadHeaderTimeout: 7 * time.Second, MaxHeaderBytes: 16384, IdleTimeout: 30 * time.Second, Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "CONNECT" {
			// Plain HTTP is always direct; the service bridge accepts HTTPS only.
			if r.URL.Scheme != "http" || r.URL.Host == "" {
				http.Error(w, "HTTPS required", 400)
				return
			}
			r.RequestURI = ""
			r.Header.Del("Proxy-Authorization")
			r.Header.Del("Proxy-Connection")
			res, e := p.transport.RoundTrip(r)
			if e != nil {
				http.Error(w, "Direct connection unavailable", 502)
				return
			}
			defer res.Body.Close()
			for k, v := range res.Header {
				if !hop(k) {
					w.Header()[k] = v
				}
			}
			w.WriteHeader(res.StatusCode)
			io.Copy(w, res.Body)
			return
		}
		host, port, e := net.SplitHostPort(r.Host)
		if e != nil || port != "443" {
			http.Error(w, "HTTPS port required", 400)
			return
		}
		host = strings.ToLower(host)
		dial := direct
		if services.Allows(host) {
			dial = relay
		}
		wait, cancel := context.WithTimeout(ctx, 15*time.Second)
		remote, e := dial(wait, "tcp", net.JoinHostPort(host, port))
		cancel()
		if e != nil {
			http.Error(w, "Connection unavailable", 502)
			return
		}
		local, rw, e := w.(http.Hijacker).Hijack()
		if e != nil {
			remote.Close()
			return
		}
		defer local.Close()
		defer remote.Close()
		p.mu.Lock()
		if p.closed {
			p.mu.Unlock()
			return
		}
		p.conns[local] = true
		p.conns[remote] = true
		p.mu.Unlock()
		defer func() { p.mu.Lock(); delete(p.conns, local); delete(p.conns, remote); p.mu.Unlock() }()
		rw.WriteString("HTTP/1.1 200 Connection Established\r\n\r\n")
		if rw.Flush() != nil {
			return
		}
		pump(local, remote, rw.Reader)
	})}
	go p.server.Serve(ln)
	return p, nil
}
func hop(k string) bool {
	switch strings.ToLower(k) {
	case "connection", "proxy-connection", "keep-alive", "transfer-encoding", "te", "trailer", "upgrade", "proxy-authenticate", "proxy-authorization":
		return true
	}
	return false
}
func pump(local, remote net.Conn, reader *bufio.Reader) {
	done := make(chan struct{}, 2)
	touch := func() {
		until := time.Now().Add(150 * time.Second)
		local.SetDeadline(until)
		remote.SetDeadline(until)
	}
	copy := func(to net.Conn, from io.Reader) {
		buf := make([]byte, 16384)
		for {
			n, e := from.Read(buf)
			if n > 0 {
				touch()
				if _, x := to.Write(buf[:n]); x != nil {
					break
				}
			}
			if e != nil {
				break
			}
		}
		done <- struct{}{}
	}
	touch()
	go copy(remote, reader)
	go copy(local, remote)
	<-done
	local.Close()
	remote.Close()
	<-done
}
func (p *Proxy) Port() int {
	_, port, _ := net.SplitHostPort(p.listener.Addr().String())
	n, _ := strconv.Atoi(port)
	return n
}
func (p *Proxy) Close() {
	p.server.Close()
	p.transport.CloseIdleConnections()
	p.mu.Lock()
	p.closed = true
	for c := range p.conns {
		c.Close()
	}
	p.mu.Unlock()
}
