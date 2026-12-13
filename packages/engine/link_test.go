package engine

import "testing"

func TestNovaLinkRejectsIncompleteOrMixedProfiles(t *testing.T) {
	for _, s := range []string{
		`{"NovaLink":{}}`,
		`{"NovaLink":null,"outbounds":[{"protocol":"freedom"}]}`,
		`{"NovaLink":{"Tag":"nova-12345678-ABCD-4321-ABCD-123456789ABC"},"RTC":{}}`,
		`{"NovaLink":{"Tag":"nova-12345678-ABCD-4321-ABCD-123456789ABC"}}`,
	} {
		if session, err := Start([]byte(s)); err == nil {
			session.Stop()
			t.Fatal("invalid Nova Link profile accepted")
		}
	}
}
