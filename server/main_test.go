package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
)

func TestAgent(t *testing.T) {
	db := open(filepath.Join(t.TempDir(), "data.db"))
	defer db.Close()
	s := httptest.NewServer(handler(db))
	defer s.Close()
	call := func(method, path, token string, b obj, status int) obj {
		t.Helper()
		data, _ := json.Marshal(b)
		req, e := http.NewRequest(method, s.URL+path, bytes.NewReader(data))
		if e != nil {
			t.Fatal(e)
		}
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		res, e := s.Client().Do(req)
		if e != nil {
			t.Fatal(e)
		}
		defer res.Body.Close()
		if res.StatusCode != status || res.Header.Get("Cache-Control") != "no-store" {
			t.Fatalf("%s %s: %d want %d", method, path, res.StatusCode, status)
		}
		var result obj
		if e = json.NewDecoder(res.Body).Decode(&result); e != nil {
			t.Fatal(e)
		}
		return result
	}
	call("GET", "/healthz", "", nil, 200)
	bind := func() string {
		b := obj{"secret": pair(db)}
		token := call("POST", "/v1/pair", "", b, 200)["token"].(string)
		call("POST", "/v1/pair", "", b, 401)
		return token
	}
	a, b := bind(), bind()
	sid := secret()
	path := "/v1/sessions/" + sid
	call("POST", "/v1/sessions", a, obj{"session_id": sid}, 200)
	receipt := "/v1/observations/" + sid
	call("GET", receipt, "", nil, 401)
	if call("GET", receipt, a, nil, 200)["session_seen"] != true || call("GET", receipt, b, nil, 200)["session_seen"] != false {
		t.Fatal("receipt ownership")
	}
	call("GET", path+"/events", b, nil, 404)
	call("DELETE", path, b, nil, 404)
	payload := obj{"session_id": sid, "probe_id": secret(), "nonce": secret()}
	call("POST", "/v1/probe", b, payload, 404)
	if call("POST", "/v1/probe", a, payload, 200)["nonce"] != payload["nonce"] {
		t.Fatal("nonce")
	}
	call("POST", "/v1/probe", a, payload, 409)
	call("POST", "/v1/probe", a, obj{"nonce": strings.Repeat("x", 3000)}, 400)
	s.CloseClientConnections()
	events := call("GET", path+"/events?after=0", a, nil, 200)["events"].([]any)
	if len(events) != 3 || events[2].(map[string]any)["phase"] != "write_finished" {
		t.Fatal(events)
	}
	call("DELETE", path, a, nil, 200)
	call("GET", path+"/events", a, nil, 404)
	call("DELETE", "/v1/device", a, nil, 200)
	call("DELETE", "/v1/device", a, nil, 401)
	expired := pair(db)
	checkExec := func(q string) {
		if _, e := db.Exec(q); e != nil {
			t.Fatal(e)
		}
	}
	checkExec("UPDATE pairs SET expires=0")
	call("POST", "/v1/pair", "", obj{"secret": expired}, 401)
	if e := clean(db); e != nil {
		t.Fatal(e)
	}
	for i := 0; i < 7; i++ {
		call("POST", "/v1/pair", "", obj{}, 401)
	}
	call("POST", "/v1/pair", "", obj{}, 429)
}
