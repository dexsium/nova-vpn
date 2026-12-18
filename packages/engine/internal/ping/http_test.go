package ping

import (
	"context"
	"crypto/x509"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func TestRetryPingDial(t *testing.T) {
	for _, tc := range []struct {
		name string
		want int
		err  error
	}{
		{"success", 1, nil},
		{"transient", 2, nil},
		{"cancel", 1, context.Canceled},
		{"persistent", 2, io.ErrUnexpectedEOF},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(t.Context())
			defer cancel()
			var count int
			err := retryPingDial(ctx, func() error {
				count++
				if tc.name == "success" || (tc.name == "transient" && count == 2) {
					return nil
				}
				if tc.name == "cancel" {
					cancel()
				}
				return io.ErrUnexpectedEOF
			})
			if !errors.Is(err, tc.err) || count != tc.want {
				t.Fatalf("dials=%d err=%v", count, err)
			}
		})
	}
}

func TestSamples(t *testing.T) {
	for _, method := range []string{"GET", "HEAD"} {
		for _, mode := range []string{"Default", "Double", "Keepalive"} {
			t.Run(method+mode, func(t *testing.T) {
				var hits, dials atomic.Int32
				srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
					if r.Method != method || r.URL.RequestURI() != "/generate_204" || r.TLS == nil || r.Close != (mode != "Keepalive") {
						t.Error("incorrect request or connection policy")
					}
					if hits.Add(1) == 1 {
						time.Sleep(15 * time.Millisecond)
					}
					w.Header().Set("Content-Length", "0")
					w.WriteHeader(204)
				}))
				defer srv.Close()
				o := Options{URL: srv.URL + "/generate_204", Method: method, Mode: mode, Timeout: 7}
				roots := x509.NewCertPool()
				roots.AddCert(srv.Certificate())
				r := o.measure(t.Context(), func(ctx context.Context, n, a string) (net.Conn, error) {
					dials.Add(1)
					return new(net.Dialer).DialContext(ctx, n, a)
				}, roots)
				requests, want := int32(2), int32(2)
				if mode == "Default" {
					requests, want = 1, 1
				}
				if mode == "Keepalive" {
					want = 1
				}
				if r.Code != "ok" || r.Status != 204 || r.Milliseconds < 1 || hits.Load() != requests || dials.Load() != want {
					t.Fatalf("reply=%+v requests=%d dials=%d", r, hits.Load(), dials.Load())
				}
			})
		}
	}
}

func TestRejectedSamples(t *testing.T) {
	var hits atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		switch r.URL.Path {
		case "/redirect":
			http.Redirect(w, r, "/ok", 302)
		case "/large":
			w.Write([]byte(strings.Repeat("x", (256<<10)+1)))
		case "/short":
			w.Header().Set("Content-Length", "4")
			w.Write([]byte("x"))
		case "/generate_204":
			w.WriteHeader(200)
		case "/stall":
			<-r.Context().Done()
		case "/mixed":
			if hits.Load() == 2 {
				w.WriteHeader(503)
			}
		default:
			w.WriteHeader(451)
		}
	}))
	defer srv.Close()
	for path, expected := range map[string]string{
		"/redirect": "http", "/large": "large", "/short": "failed", "/generate_204": "http",
		"/451": "http", "/mixed": "ok", "/stall": "timeout",
	} {
		t.Run(path, func(t *testing.T) {
			hits.Store(0)
			o := Options{Method: "GET", Mode: "Double", Timeout: 5, URL: srv.URL + path}
			ctx, cancel := context.WithTimeout(t.Context(), 500*time.Millisecond)
			defer cancel()
			r := o.Measure(ctx, new(net.Dialer).DialContext)
			if r.Code != expected || (expected != "ok" && r.Milliseconds != 0) || (path != "/stall" && hits.Load() != 2) {
				t.Fatalf("reply=%+v requests=%d", r, hits.Load())
			}
		})
	}
}

func TestInvalidInput(t *testing.T) {
	o := Options{Method: "GET", Mode: "Double", Timeout: 5}
	for _, u := range []string{"", "file:///test", "http://user:secret@example.invalid", "https://example.invalid:99999"} {
		o.URL = u
		if o.Valid() {
			t.Fatal("invalid address accepted")
		}
	}
	o.URL = "https://example.invalid"
	o.Timeout = 16
	if o.Valid() {
		t.Fatal("oversized timeout accepted")
	}
	o.Timeout = 7
	if o.Measure(t.Context(), nil).Code != "invalid" {
		t.Fatal("missing proxy accepted")
	}
}
