// Synthetic local fixture only. No subscription or production credentials.
package main

import (
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"log"
	"math/big"
	"net/http"
	"strings"
	"sync/atomic"
	"time"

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
		"streamSettings": map[string]any{"network": "tcp", "security": "reality", "realitySettings": map[string]any{"dest": "127.0.0.1:18092", "serverNames": []string{"www.microsoft.com"}, "privateKey": base64.RawURLEncoding.EncodeToString(key.Bytes()), "shortIds": []string{"0123456789abcdef"}}}})
	cert, private, root := fixtureCertificate()
	fmt.Println("NOVA_FIXTURE_ROOT_CERT", base64.StdEncoding.EncodeToString([]byte(root)))
	controlCert, err := tls.X509KeyPair([]byte(cert), []byte(private))
	if err != nil {
		log.Fatal(err)
	}
	camouflage, err := tls.Listen("tcp", "127.0.0.1:18092", &tls.Config{Certificates: []tls.Certificate{controlCert}, MinVersion: tls.VersionTLS13, MaxVersion: tls.VersionTLS13, CurvePreferences: []tls.CurveID{tls.X25519}})
	if err != nil {
		log.Fatal(err)
	}
	go http.Serve(camouflage, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204) }))
	go func() {
		control := &http.Server{Addr: "127.0.0.1:18091", TLSConfig: &tls.Config{Certificates: []tls.Certificate{controlCert}}, Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/generate_204" {
				http.NotFound(w, r)
				return
			}
			w.WriteHeader(204)
		})}
		log.Fatal(control.ListenAndServeTLS("", ""))
	}()
	for _, port := range []int{18085, 18086} {
		stream := map[string]any{"network": "hysteria", "security": "tls", "hysteriaSettings": map[string]any{"version": 2}, "tlsSettings": map[string]any{"alpn": []string{"h3"}, "certificates": []any{map[string]any{"certificate": strings.Split(cert, "\n"), "key": strings.Split(private, "\n")}}}}
		if port == 18086 {
			stream["finalmask"] = map[string]any{"udp": []any{map[string]any{"type": "salamander", "settings": map[string]any{"password": "fixture-mask"}}}, "quicParams": map[string]any{"congestion": "bbr", "maxIdleTimeout": 60, "disablePathMTUDiscovery": true}}
		}
		in = append(in, map[string]any{"listen": "0.0.0.0", "port": port, "protocol": "hysteria", "tag": fmt.Sprint("hysteria-", port), "settings": map[string]any{"version": 2, "clients": []any{map[string]any{"auth": "nova-fixture-auth"}}}, "streamSettings": stream})
	}
	// 10.0.2.2 means the host only inside the emulator. Translate the probe
	// destination at the fixture's outbound, while real HTTPS controls keep
	// the normal internet outbound. Never apply this to production profiles.
	config, _ := json.Marshal(map[string]any{"log": map[string]any{"loglevel": "warning"}, "inbounds": in,
		"outbounds": []any{map[string]any{"protocol": "freedom", "tag": "internet"}, map[string]any{"protocol": "freedom", "tag": "fixture", "settings": map[string]any{"redirect": "127.0.0.1:18090"}}, map[string]any{"protocol": "freedom", "tag": "control", "settings": map[string]any{"redirect": "127.0.0.1:18091"}}},
		"routing":   map[string]any{"rules": []any{map[string]any{"type": "field", "domain": []string{"full:cp.cloudflare.com"}, "port": "443", "outboundTag": "control"}, map[string]any{"type": "field", "ip": []string{"10.0.2.2"}, "port": "18090", "outboundTag": "fixture"}}}})
	instance, err := core.StartInstance("json", config)
	if err != nil {
		log.Fatal(err)
	}
	defer instance.Close()
	log.Print("NOVA_FIXTURE_READY")
	log.Fatal(http.ListenAndServe("0.0.0.0:18090", nil))
}

func fixtureCertificate() (string, string, string) {
	caKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		log.Fatal(err)
	}
	ca := &x509.Certificate{SerialNumber: big.NewInt(1), Subject: pkix.Name{CommonName: "Nova disposable fixture CA"}, NotBefore: time.Now().Add(-time.Hour), NotAfter: time.Now().Add(24 * time.Hour), IsCA: true, BasicConstraintsValid: true, KeyUsage: x509.KeyUsageCertSign | x509.KeyUsageDigitalSignature}
	caDER, err := x509.CreateCertificate(rand.Reader, ca, ca, &caKey.PublicKey, caKey)
	if err != nil {
		log.Fatal(err)
	}
	leafKey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		log.Fatal(err)
	}
	leaf := &x509.Certificate{SerialNumber: big.NewInt(2), DNSNames: []string{"nova-fixture.test", "cp.cloudflare.com", "www.microsoft.com"}, NotBefore: ca.NotBefore, NotAfter: ca.NotAfter, KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}}
	leafDER, err := x509.CreateCertificate(rand.Reader, leaf, ca, &leafKey.PublicKey, caKey)
	if err != nil {
		log.Fatal(err)
	}
	keyDER, err := x509.MarshalPKCS8PrivateKey(leafKey)
	if err != nil {
		log.Fatal(err)
	}
	encode := func(kind string, data []byte) string {
		return strings.TrimSpace(string(pem.EncodeToMemory(&pem.Block{Type: kind, Bytes: data})))
	}
	return encode("CERTIFICATE", leafDER), encode("PRIVATE KEY", keyDER), encode("CERTIFICATE", caDER)
}
