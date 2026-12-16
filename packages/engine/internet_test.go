package engine

import (
	"crypto/x509"
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

const internetTestTag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"

func waitInternet(t *testing.T, tunnel *Tunnel, roots *x509.CertPool, expected int) {
	t.Helper()
	for until := time.Now().Add(4 * time.Second); time.Now().Before(until); {
		state := tunnel.internetStatus(internetTestTag, false, time.Now(), roots)
		if state == expected {
			return
		}
		if state != internetChecking {
			t.Fatalf("status %d, want %d", state, expected)
		}
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatal("dashboard never got a result")
}

func TestInternetRequiresTwoVerifiedReplies(t *testing.T) {
	var count, ok atomic.Int32
	tunnel, roots := controlFixture(t, internetTestTag, func(w http.ResponseWriter, r *http.Request) {
		count.Add(1)
		if r.Method != "GET" || r.URL.RequestURI() != "/generate_204" || r.TLS == nil || r.Host != r.TLS.ServerName ||
			(r.Host != controlHost && r.Host != secondControlHost) || r.Header.Get("Authorization") != "" || r.Header.Get("Cookie") != "" {
			t.Error("unexpected control request")
		}
		passed := ok.Load()
		if passed == 2 || (passed == 1 && r.Host == controlHost) {
			w.WriteHeader(204)
		} else {
			// A real TLS reply and several KB of data are not an internet check.
			w.WriteHeader(200)
			w.Write([]byte(strings.Repeat("x", 3072)))
		}
	})
	tunnel.SetRouteNetwork(2)
	tunnel.replyFlag(tunnel.generation()).Store(true)
	if !tunnel.HasReply() {
		t.Fatal("missing passive traffic")
	}
	if tunnel.InternetStatus("nova-12345678-ABCD-4321-ABCD-123456789ABD", false) != internetUnconfirmed {
		t.Fatal("accepted wrong outbound")
	}
	for i, expected := range []int{internetUnconfirmed, internetPartial, internetVerified} {
		ok.Store(int32(i))
		if tunnel.internetStatus(internetTestTag, true, time.Now(), roots) != internetChecking {
			t.Fatal("did not start fresh")
		}
		waitInternet(t, tunnel, roots, expected)
		for range 5 {
			if tunnel.internetStatus(internetTestTag, false, time.Now(), roots) != expected {
				t.Fatal("unstable status")
			}
		}
		if count.Load() != int32((i+1)*2) {
			t.Fatalf("unexpected request count %d", count.Load())
		}
	}
	ok.Store(0)
	if tunnel.internetStatus(internetTestTag, false, time.Now().Add(31*time.Second), roots) != internetChecking {
		t.Fatal("expired success survived")
	}
	waitInternet(t, tunnel, roots, internetUnconfirmed)
	if count.Load() != 8 {
		t.Fatal("missing revalidation")
	}
	ok.Store(2)
	tunnel.internetStatus(internetTestTag, true, time.Now(), x509.NewCertPool())
	waitInternet(t, tunnel, x509.NewCertPool(), internetUnconfirmed)
	if count.Load() != 8 {
		t.Fatal("untrusted certificate was accepted")
	}
}

func TestInternetChangeOfNetwork(t *testing.T) {
	waiting := make(chan struct{}, 2)
	release := make(chan struct{})
	var mobile atomic.Bool
	tunnel, roots := controlFixture(t, internetTestTag, func(w http.ResponseWriter, r *http.Request) {
		if mobile.Load() {
			w.WriteHeader(503)
			return
		}
		waiting <- struct{}{}
		<-release
		w.WriteHeader(204)
	})
	defer close(release)
	tunnel.SetRouteNetwork(1)
	if tunnel.internetStatus(internetTestTag, false, time.Now(), roots) != internetChecking {
		t.Fatal("check not started")
	}
	for range 2 {
		select {
		case <-waiting:
		case <-time.After(3 * time.Second):
			t.Fatal("no HTTPS request")
		}
	}
	tunnel.routes.Lock()
	first := tunnel.routes.health
	tunnel.routes.Unlock()
	for range 10 {
		if tunnel.internetStatus(internetTestTag, true, time.Now(), roots) != internetChecking {
			t.Fatal("not pending")
		}
	}
	tunnel.routes.Lock()
	same := first == tunnel.routes.health
	tunnel.routes.Unlock()
	if !same {
		t.Fatal("duplicate checks")
	}
	mobile.Store(true)
	tunnel.SetRouteNetwork(2)
	waitInternet(t, tunnel, roots, internetUnconfirmed)
	tunnel.SetPhysicalInterface(11)
	if tunnel.internetStatus(internetTestTag, false, time.Now(), roots) != internetChecking {
		t.Fatal("reused old interface")
	}
	waitInternet(t, tunnel, roots, internetUnconfirmed)
	tunnel.SetRouteNetwork(4)
	if tunnel.InternetStatus(internetTestTag, false) != internetUnconfirmed {
		t.Fatal("positive offline result")
	}
}

func TestInternetDeadline(t *testing.T) {
	now := time.Now()
	for n := 0; n < 2; n++ {
		cancelled := false
		c := internetCheck{deadline: now.Add(checkDeadline), completed: n, passed: n, cancel: func() { cancelled = true }}
		if c.status(now) != internetChecking || cancelled {
			t.Fatal("ended early")
		}
		if c.status(now.Add(checkDeadline)) != internetUnconfirmed+n || !cancelled {
			t.Fatal("did not fail closed at deadline")
		}
		if c.expires.Sub(c.deadline) != 15*time.Second {
			t.Fatal("wrong retry interval")
		}
	}
}
