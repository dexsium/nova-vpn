package main

import (
	"net/http/httptest"
	"testing"
)

func TestRestricted(t *testing.T) {
	for _, path := range []string{"/v1/device", "/nova-diagnostics/v1/sessions", "/nova-diagnostics/healthz?x=1", "/nova-diagnostics/../admin", "/nova-diagnostics/http://test.invalid", "/nova-diagnostics/v1/pair"} {
		w := httptest.NewRecorder()
		serve(w, httptest.NewRequest("GET", path, nil))
		if w.Code != 404 {
			t.Fatal(path)
		}
	}
}
