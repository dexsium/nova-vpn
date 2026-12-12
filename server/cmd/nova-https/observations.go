package main

import (
	"crypto/tls"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"regexp"
	"strconv"
	"sync"
	"time"
)

// No peer addresses, HTTP content, tokens or TLS parameters are retained.
// These are independent counts, not a way to identify an unauthenticated device.
const horizon = 86400

type bucket struct {
	second                       int64
	TCP, Hello, Incomplete, HTTP uint32
}
type counters struct {
	mu      sync.Mutex
	started int64
	seconds [horizon]bucket
}

var ingress = &counters{started: time.Now().Unix()}
var observationPath = regexp.MustCompile("^GET /v1/observations/([0-9A-Fa-f-]{36})/([0-9]{10})/([0-9]{10})$")

func (c *counters) add(at int64, event string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	b := &c.seconds[at%horizon]
	if b.second != at {
		*b = bucket{second: at}
	}
	switch event {
	case "tcp":
		b.TCP++
	case "hello":
		b.Hello++
	case "incomplete":
		b.Incomplete++
	case "http":
		b.HTTP++
	}
}

func (c *counters) install(s *http.Server) {
	s.ConnState = func(conn net.Conn, state http.ConnState) {
		switch state {
		case http.StateNew:
			c.add(time.Now().Unix(), "tcp")
		case http.StateActive:
			c.add(time.Now().Unix(), "http")
		case http.StateClosed:
			if tc, ok := conn.(*tls.Conn); ok && !tc.ConnectionState().HandshakeComplete {
				c.add(time.Now().Unix(), "incomplete")
			}
		}
	}
	s.TLSConfig.GetConfigForClient = func(*tls.ClientHelloInfo) (*tls.Config, error) {
		c.add(time.Now().Unix(), "hello")
		return nil, nil
	}
}

type observation struct {
	Session    *bool  `json:"session_seen"`
	Covered    bool   `json:"covered"`
	TCP        uint64 `json:"tcp_count"`
	Hello      uint64 `json:"hello_count"`
	Incomplete uint64 `json:"incomplete_count"`
	HTTP       uint64 `json:"http_count"`
}

func (c *counters) report(data []byte, from, until string, now int64) ([]byte, error) {
	var r observation
	a, ea := strconv.ParseInt(from, 10, 64)
	b, eb := strconv.ParseInt(until, 10, 64)
	if ea != nil || eb != nil || a <= 0 || b < a || b-a > 60 || json.Unmarshal(data, &r) != nil || r.Session == nil {
		return nil, errors.New("invalid observation")
	}
	// Never include the request which is fetching the report. Require a
	// completed window and do not turn a restart or clock skew into a zero.
	if a > c.started && a > now-horizon && b < now-2 {
		r.Covered = true
		c.mu.Lock()
		for sec := a; sec <= b; sec++ {
			v := c.seconds[sec%horizon]
			if v.second == sec {
				r.TCP += uint64(v.TCP)
				r.Hello += uint64(v.Hello)
				r.Incomplete += uint64(v.Incomplete)
				r.HTTP += uint64(v.HTTP)
			}
		}
		c.mu.Unlock()
	}
	return json.Marshal(r)
}
