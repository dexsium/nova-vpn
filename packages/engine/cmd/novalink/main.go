// The server accepts a private identity file only. Never print provisioning data.
package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"net"
	"net/netip"
	"os"
	"os/signal"
	"syscall"

	"nova.local/engine/internal/novalink"
)

func exclusive(path string, data []byte) error {
	f, e := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if e != nil {
		return e
	}
	_, e = f.Write(data)
	closeErr := f.Close()
	if e != nil {
		return e
	}
	return closeErr
}
func run() error {
	initKey := flag.Bool("init", false, "create an identity and exit")
	path := flag.String("identity", "identity.json", "private identity file")
	gateway := flag.String("gateway", "", "public IPv4:port for provisioning")
	profile := flag.String("profile", "", "write a private enrollment link here and exit")
	listen := flag.String("listen", "127.0.0.1:18443", "dedicated UDP listen address")
	flag.Parse()
	if *initKey {
		id, e := novalink.Generate()
		if e != nil {
			return e
		}
		b, e := json.Marshal(id)
		if e != nil {
			return e
		}
		return exclusive(*path, b)
	}
	var id novalink.Identity
	raw, e := os.ReadFile(*path)
	if e != nil {
		return e
	}
	if json.Unmarshal(raw, &id) != nil || len(id.Key) != 32 || len(id.Certificate) == 0 {
		return errors.New("invalid identity")
	}
	if *profile != "" {
		a, e := netip.ParseAddrPort(*gateway)
		if e != nil || !a.Addr().Is4() || a.Port() == 0 {
			return errors.New("invalid gateway")
		}
		data, e := json.Marshal(novalink.Config{Gateway: a.String(), Key: id.Key, Certificate: id.Certificate})
		if e != nil {
			return e
		}
		return exclusive(*profile, []byte("novalink://"+base64.RawURLEncoding.EncodeToString(data)+"\n"))
	}
	conn, e := net.ListenPacket("udp4", *listen)
	if e != nil {
		return e
	}
	defer conn.Close()
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer cancel()
	err := novalink.Serve(ctx, conn, id)
	if ctx.Err() != nil {
		return nil
	}
	return err
}
func main() {
	if run() != nil {
		fmt.Fprintln(os.Stderr, "Nova Link failed. Check identity, permissions and listen address.")
		os.Exit(1)
	}
}
