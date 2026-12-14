package engine

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"strings"
	"testing"

	"golang.org/x/net/dns/dnsmessage"
)

func TestJournalPrivacyAndClear(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	tunnel := &Tunnel{ctx: ctx}
	g := tunnel.generation()
	tunnel.SetRouteNetwork(2)
	sample := func() decision {
		d := decision{Route: "direct", Reason: "default", Transport: "TCP", Stage: "dial"}
		tunnel.begin(&d, 443, "Shop.Example.Net.")
		tunnel.record(g, d)
		return d
	}
	d := sample()
	if d.Host != "shop.example.net" || d.Link != "cellular" || d.Flow == 0 {
		t.Fatal(d)
	}
	tunnel.failed(g, d, "read", errors.New("URL /secret?code=private"))
	if strings.Contains(string(tunnel.RouteStatus()), "shop.example.net") {
		t.Fatal("name in ordinary status")
	}
	report := string(tunnel.RouteJournal(0))
	if strings.Contains(report, "secret") || !strings.Contains(report, "shop.example.net") {
		t.Fatal("unsafe or empty report")
	}
	for _, bad := range []string{"https://example.com/a", "name:pass@example.com", "host.test/abc", "127.0.0.1", "example.com?token=abc", "private.example.net\n"} {
		if journalName(bad) != "" {
			t.Fatal("not a hostname")
		}
	}
	tunnel.RouteJournal(1)
	tunnel.record(g, d)
	var log struct{ Events []decision }
	if err := json.Unmarshal(tunnel.RouteJournal(0), &log); err != nil || len(log.Events) != 0 {
		t.Fatal("stale event after clear")
	}
	for i := 0; i < journalSize+5; i++ {
		sample()
	}
	if err := json.Unmarshal(tunnel.RouteJournal(0), &log); err != nil || len(log.Events) != journalSize || log.Events[0].ID <= log.Events[1].ID || log.Events[0].Time == 0 {
		t.Fatal("ring or timestamp")
	}
}
func TestJournalDNSAndHTTP(t *testing.T) {
	q := dnsmessage.Question{Name: dnsmessage.MustNewName("shop.example.net."), Type: dnsmessage.TypeAAAA, Class: dnsmessage.ClassINET}
	if dnsKind(q) != "AAAA" {
		t.Fatal("missing record type")
	}
	for code, detail := range map[dnsmessage.RCode]string{2: "servfail", 3: "nxdomain", 5: "refused-dns"} {
		m := dnsmessage.Message{Header: dnsmessage.Header{ID: 5, Response: true, RCode: code}, Questions: []dnsmessage.Question{q}}
		b, _ := m.Pack()
		accepted, label := dnsResult(b, true, 5, q)
		if detail != label || accepted != (code == 3) {
			t.Fatal(detail, label)
		}
	}
	if got := requestKind([][]byte{[]byte("GET /secret?q=hidden HTTP/1.1\r\nHost: example.net\r\n\r\n")}, false, "example.net"); got != "GET" {
		t.Fatal("URL leaked")
	}
}

func TestLateNameStaysWithOneFlow(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	tunnel := &Tunnel{ctx: ctx}
	g := tunnel.generation()
	d := decision{Transport: "TCP", Route: "vpn", Reason: "ip", Stage: "dial"}
	tunnel.begin(&d, 80, "")
	tunnel.record(g, d)
	tunnel.observeFirst(g, d, []byte("GET /secret?token=hidden HTTP/1.1\r\nHost: shop.example.net\r\nCookie: abc\r\n\r\n"), false)
	tunnel.failed(g, d, "read", context.DeadlineExceeded)
	other := decision{Transport: "TCP", Route: "vpn", Reason: "ip", Stage: "dial"}
	tunnel.begin(&other, 80, "")
	tunnel.failed(g, other, "dial", context.DeadlineExceeded)
	var log struct{ Events []decision }
	data := tunnel.RouteJournal(0)
	if json.Unmarshal(data, &log) != nil || len(log.Events) != 4 || log.Events[0].Host != "" || log.Events[1].Host != "shop.example.net" || log.Events[1].Request != "GET" || log.Events[1].Detail != "timeout" || strings.Contains(string(data), "secret") || strings.Contains(string(data), "Cookie") {
		t.Fatal("flow association or privacy error")
	}
}

func TestPushLogEvidence(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	tunnel := &Tunnel{ctx: ctx}
	g := tunnel.generation()
	for _, tc := range []struct {
		name, ip string
		port     uint16
		want     string
	}{
		{"", "17.0.0.1", 443, ""},
		{"shop.example.org", "17.0.0.1", 443, ""},
		{"", "17.0.0.1", 5223, "candidate"},
		{"", "2620:149:a44::1", 5223, "candidate"},
		{"init.push.apple.com", "192.0.2.1", 443, "init"},
		{"12-courier.push.apple.com", "192.0.2.1", 443, "courier"},
		{"courier.push.apple.com.example.org", "192.0.2.1", 443, ""},
		{"api.push.apple.com", "192.0.2.1", 443, "sender"},
	} {
		d := decision{Route: "direct", Reason: "default", Transport: "TCP", Stage: "dial", Address: tc.ip}
		tunnel.begin(&d, tc.port, tc.name)
		if pushService(d) != tc.want {
			t.Fatal(tc.name, tc.want)
		}
		tunnel.record(g, d)
	}
	for i := 0; i < journalSize+1; i++ {
		tunnel.record(g, decision{Route: "direct", Address: "192.0.2.77"})
	}
	var report struct{ Events []decision }
	data := tunnel.RouteJournal(2)
	if json.Unmarshal(data, &report) != nil || len(report.Events) != 5 || report.Events[1].Host != "12-courier.push.apple.com" || report.Events[1].Address != "192.0.2.1" {
		t.Fatal("push filter incorrect")
	}
	if strings.Contains(string(tunnel.RouteStatus()), "192.0.2.77") {
		t.Fatal("raw IP in routine status")
	}
	tunnel.RouteJournal(1)
	if json.Unmarshal(tunnel.RouteJournal(2), &report) != nil || len(report.Events) > 0 {
		t.Fatal("APNs not cleared")
	}
}

func TestTransferFailureCategories(t *testing.T) {
	for message, want := range map[string]string{
		"connection reset by peer":          "reset",
		"connection aborted":                "aborted",
		"endpoint is closed for send":       "endpoint-closed",
		"network is unreachable":            "route",
		"operation timed out":               "timeout",
		"connection reset by peer /private": "other",
	} {
		err := &net.OpError{Op: "write", Net: "tcp", Err: errors.New(message)}
		if got := failureKind(err); got != want {
			t.Fatalf("got %s, expected %s", got, want)
		}
	}
	if failureKind(io.ErrClosedPipe) != "pipe" || failureKind(context.Canceled) != "cancelled" {
		t.Fatal("unclassified copy termination")
	}
}

func TestReplyEvidenceSurvivesRingRollover(t *testing.T) {
	tunnel := &Tunnel{ctx: context.Background()}
	g := tunnel.generation()
	for _, seen := range []bool{false, true} {
		d := decision{Route: "vpn", Reason: "domain", Transport: "TCP", ReplySeen: &seen}
		tunnel.begin(&d, 443, "shop.example.net")
		for i := 0; i < journalSize; i++ {
			tunnel.record(g, decision{Stage: "dial"})
		}
		tunnel.failed(g, d, "download", io.ErrClosedPipe)
		var log struct{ Events []decision }
		if err := json.Unmarshal(tunnel.RouteJournal(0), &log); err != nil {
			t.Fatal(err)
		}
		r := log.Events[0]
		if r.Detail != "pipe" || r.Stage != "download" || r.ReplySeen == nil || *r.ReplySeen != seen {
			t.Fatal(r)
		}
	}
}
