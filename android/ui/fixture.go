// Synthetic local fixture only. No subscription or production credentials.
package main

import (
	"crypto/ecdh"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"sync/atomic"

	"github.com/xtls/xray-core/core"
	_ "github.com/xtls/xray-core/main/distro/all"
)

func main() {
	var requests atomic.Int64
	http.HandleFunc("/nova", func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		w.Header().Set("Content-Type", "text/plain")
		fmt.Fprint(w, "NOVA_VPN_FIXTURE_OK")
	})
	http.HandleFunc("/count", func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, requests.Load()) })
	var in []any
	for i, transport := range []string{"tcp", "ws", "xhttp"} {
		stream := map[string]any{"network": transport, "security": "none"}
		if transport != "tcp" {
			stream[transport+"Settings"] = map[string]any{"path": "/nova-vless"}
		}
		in = append(in, map[string]any{"listen": "0.0.0.0", "port": 18081 + i, "protocol": "vless", "tag": transport,
			"settings": map[string]any{"decryption": "none", "clients": []any{map[string]any{"id": "11111111-2222-4333-8444-555555555555"}}}, "streamSettings": stream})
	}
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		log.Fatal(err)
	}
	fmt.Println("NOVA_FIXTURE_PUBLIC_KEY", base64.RawURLEncoding.EncodeToString(key.PublicKey().Bytes()))
	in = append(in, map[string]any{"listen": "0.0.0.0", "port": 18084, "protocol": "vless", "tag": "reality",
		"settings":       map[string]any{"decryption": "none", "clients": []any{map[string]any{"id": "11111111-2222-4333-8444-555555555555", "flow": "xtls-rprx-vision"}}},
		"streamSettings": map[string]any{"network": "tcp", "security": "reality", "realitySettings": map[string]any{"dest": "www.microsoft.com:443", "serverNames": []string{"www.microsoft.com"}, "privateKey": base64.RawURLEncoding.EncodeToString(key.Bytes()), "shortIds": []string{"0123456789abcdef"}}}})
	// 10.0.2.2 means the host only inside the emulator. Translate the probe
	// destination at the fixture's outbound, while real HTTPS controls keep
	// the normal internet outbound. Never apply this to production profiles.
	config, _ := json.Marshal(map[string]any{"log": map[string]any{"loglevel": "warning"}, "inbounds": in,
		"outbounds": []any{map[string]any{"protocol": "freedom", "tag": "internet"}, map[string]any{"protocol": "freedom", "tag": "fixture", "settings": map[string]any{"redirect": "127.0.0.1:18090"}}},
		"routing":   map[string]any{"rules": []any{map[string]any{"type": "field", "ip": []string{"10.0.2.2"}, "port": "18090", "outboundTag": "fixture"}}}})
	instance, err := core.StartInstance("json", config)
	if err != nil {
		log.Fatal(err)
	}
	defer instance.Close()
	log.Print("NOVA_FIXTURE_READY")
	log.Fatal(http.ListenAndServe("0.0.0.0:18090", nil))
}
