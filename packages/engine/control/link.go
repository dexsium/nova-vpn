package control

import (
	"context"
	"encoding/json"
	"time"

	"nova.local/engine/internal/novalink"
)

func CheckRelay(address string) string { return novalink.ProbeRelay(address, nil) }

// CheckLink only authenticates the relay and gateway. It never requests an exit destination.
func CheckLink(data []byte) string {
	var p struct{ NovaLink novalink.Config }
	if len(data) > 16384 || json.Unmarshal(data, &p) != nil {
		return "profile"
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	c, err := novalink.Connect(ctx, p.NovaLink)
	if err != nil {
		if ctx.Err() != nil {
			return "timeout"
		}
		switch err.Error() {
		case "TURN TLS unavailable":
			return "tls"
		case "TURN allocation failed", "TURN listener failed":
			return "allocation"
		case "gateway handshake failed":
			return "gateway"
		case "Nova Link request denied":
			return "auth"
		default:
			return "profile"
		}
	}
	c.Close()
	return "ok"
}
