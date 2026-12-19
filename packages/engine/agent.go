package engine

import (
	"context"
	"errors"
	xnet "github.com/xtls/xray-core/common/net"
	"github.com/xtls/xray-core/common/session"
	"github.com/xtls/xray-core/core"
	"net"
	"nova.local/engine/internal/agentlink"
)

// Probe uses this instance's configured outbound. Never fall back to a direct connection.
func (t *Tunnel) Probe(data []byte) []byte {
	if t.telegram != nil {
		return nil
	}
	return agentlink.Do(t.ctx, data, func(ctx context.Context, network, address string) (net.Conn, error) {
		host, port, e := net.SplitHostPort(address)
		if e != nil || port != "17892" || net.ParseIP(host) == nil {
			return nil, errors.New("bad diagnostic target")
		}
		if t.nova != nil {
			return t.nova.Dial(ctx, network, address)
		}
		if t.profile.primary != "" {
			ctx = session.SetForcedOutboundTagToContext(ctx, t.profile.primary)
		}
		return core.Dial(ctx, t.core, xnet.TCPDestination(xnet.IPAddress(net.ParseIP(host)), 17892))
	})
}
