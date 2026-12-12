package engine

import "testing"

func TestHysteria2Configuration(t *testing.T) {
	tunnel, err := Start([]byte(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"hysteria","settings":{"version":2,"address":"127.0.0.1","port":443},"streamSettings":{"network":"hysteria","security":"tls","tlsSettings":{"serverName":"example.org"},"hysteriaSettings":{"version":2,"auth":"fixture"}}}]}`))
	if err != nil {
		t.Fatal(err)
	}
	tunnel.Stop()
}
