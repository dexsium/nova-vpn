package main

import (
	"crypto/tls"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"
	"time"
)

func TestPreTLS(t *testing.T) {
	now := time.Now().Unix()
	stats := &counters{started: now - 5}
	s := httptest.NewUnstartedServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(204) }))
	s.TLS = &tls.Config{MinVersion: tls.VersionTLS13}
	s.Config.TLSConfig = s.TLS
	stats.install(s.Config)
	s.StartTLS()
	defer s.Close()
	c, e := net.DialTimeout("tcp", s.Listener.Addr().String(), time.Second)
	if e != nil {
		t.Fatal(e)
	}
	c.Close()
	response, e := s.Client().Get(s.URL)
	if e != nil {
		t.Fatal(e)
	}
	response.Body.Close()
	var r observation
	read := func(at int64) {
		b, e := stats.report([]byte(`{"session_seen":false}`), strconv.FormatInt(now, 10), strconv.FormatInt(now+4, 10), at)
		if e != nil || json.Unmarshal(b, &r) != nil {
			t.Fatal(e)
		}
	}
	for i := 0; i < 100; i++ {
		read(now + 12)
		if r.Incomplete == 1 {
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if !r.Covered || r.TCP != 2 || r.Hello != 1 || r.Incomplete != 1 || r.HTTP != 1 {
		t.Fatal(r)
	}
	read(now + 5)
	if r.Covered {
		t.Fatal("included current query")
	}
	read(now + horizon)
	if r.Covered {
		t.Fatal("old data")
	}
	stats.started = now + 1
	read(now + 20)
	if r.Covered {
		t.Fatal("restart")
	}
}
