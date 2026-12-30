package engine

import (
	"encoding/json"
	"net/http"
	"strings"
	"sync/atomic"
	"testing"
)

func TestAccountSelectedOutboundAndTLS(t *testing.T) {
	const tag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"
	var status, hits atomic.Int32
	status.Store(401)
	tunnel, roots := controlFixture(t, tag, func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		if r.TLS == nil || r.Header.Get("Authorization") != "Bearer fixture-account-token" || r.URL.Path != "/api/cabinet/auth/me" {
			t.Error("account request lost its secure destination or headers")
		}
		w.Header().Set("WWW-Authenticate", "Bearer")
		w.Header().Set("Location", "https://outside.example/")
		w.WriteHeader(int(status.Load()))
		w.Write([]byte(`{"id":771}`))
	})
	req := accountRequest{URL: "https://" + controlHost + "/api/cabinet/auth/me", Method: "GET", Tag: tag, Headers: map[string]string{"Authorization": "Bearer fixture-account-token", "Accept": "application/json"}}
	run := func() (out accountReply) {
		b, _ := json.Marshal(req)
		if e := json.Unmarshal(tunnel.accountHTTP(b, roots), &out); e != nil {
			t.Fatal(e)
		}
		return
	}
	for _, code := range []int32{401, 200, 302} {
		status.Store(code)
		out := run()
		if out.Status != int(code) || out.Error != "" || string(out.Body) != `{"id":771}` {
			t.Fatal("status or body lost", out.Status, out.Error)
		}
	}
	if hits.Load() != 3 {
		t.Fatal("redirect or request was replayed")
	}
	b, _ := json.Marshal(req)
	var untrusted accountReply
	json.Unmarshal(tunnel.AccountHTTP(b), &untrusted)
	if untrusted.Error != "untrusted" || hits.Load() != 3 {
		t.Fatal("untrusted TLS accepted")
	}
	req.Tag = "nova-00000000-0000-0000-0000-000000000000"
	out := run()
	if out.Error != "profile" || hits.Load() != 3 {
		t.Fatal("missing selected outbound used a direct fallback")
	}
}
func TestAccountRejectsUnsafeRequests(t *testing.T) {
	const tag = "nova-12345678-ABCD-4321-ABCD-123456789ABC"
	var hits atomic.Int32
	tunnel, roots := controlFixture(t, tag, func(http.ResponseWriter, *http.Request) { hits.Add(1) })
	for _, raw := range []accountRequest{
		{URL: "http://" + controlHost + "/api/cabinet/auth/me", Method: "GET", Tag: tag},
		{URL: "https://" + controlHost + "/outside", Method: "GET", Tag: tag},
		{URL: "https://user:pass@" + controlHost + "/api/cabinet/auth/me", Method: "GET", Tag: tag},
		{URL: "https://" + controlHost + "/api/cabinet/auth/me", Method: "CONNECT", Tag: tag},
		{URL: "https://" + controlHost + "/api/cabinet/auth/me", Method: "GET", Tag: tag, Headers: map[string]string{"Host": "other.example"}},
		{URL: "https://" + controlHost + "/api/cabinet/auth/me", Method: "GET", Tag: tag, Headers: map[string]string{"Authorization": "Bearer bad\r\nheader: forged"}},
	} {
		b, _ := json.Marshal(raw)
		var out accountReply
		json.Unmarshal(tunnel.accountHTTP(b, roots), &out)
		if out.Error != "invalid" || hits.Load() != 0 || strings.Contains(string(out.Body), "Bearer") {
			t.Fatal("unsafe request was sent", out.Error)
		}
	}
}
