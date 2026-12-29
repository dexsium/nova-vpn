// Package engine connects NetworkExtension packet buffers to Xray.
package engine

import (
	"context"
	"encoding/json"
	"errors"
	"github.com/xtls/xray-core/core"
	_ "github.com/xtls/xray-core/main/distro/all"
	"gvisor.dev/gvisor/pkg/buffer"
	"gvisor.dev/gvisor/pkg/tcpip"
	"gvisor.dev/gvisor/pkg/tcpip/adapters/gonet"
	"gvisor.dev/gvisor/pkg/tcpip/header"
	"gvisor.dev/gvisor/pkg/tcpip/link/channel"
	"gvisor.dev/gvisor/pkg/tcpip/network/ipv4"
	"gvisor.dev/gvisor/pkg/tcpip/network/ipv6"
	"gvisor.dev/gvisor/pkg/tcpip/stack"
	"gvisor.dev/gvisor/pkg/tcpip/transport/tcp"
	"gvisor.dev/gvisor/pkg/tcpip/transport/udp"
	"gvisor.dev/gvisor/pkg/waiter"
	"io"
	"net"
	"net/netip"
	"nova.local/engine/internal/novalink"
	"nova.local/engine/internal/telegram"
	"runtime"
	"runtime/debug"
	"sync"
	"sync/atomic"
	"time"
)

type Tunnel struct {
	pings        activePing
	physical     atomic.Int64
	dialDirect   directDial
	dnsMu        sync.RWMutex
	networkDNS   []netip.Addr
	stub4, stub6 netip.Addr // immutable once packet processing begins
	routes       routeState
	ctx          context.Context
	cancel       context.CancelFunc
	core         *core.Instance
	nova         *novalink.Client
	telegram     *telegram.Client
	serviceProxy *telegram.Proxy
	services     telegram.Services
	tag          string
	profile      profileRouting
	link         *channel.Endpoint
	stack        *stack.Stack
	once         sync.Once
	flows        flowBudget
}

func Start(config []byte) (*Tunnel, error) {
	if runtime.GOOS == "ios" {
		// Leave room for the extension, packet buffers and Objective-C objects.
		debug.SetMemoryLimit(24 << 20)
		debug.SetGCPercent(40)
	}
	ctx, cancel := context.WithCancel(context.Background())
	var envelope struct {
		NovaLink, Telegram json.RawMessage
		Routing, DNS       json.RawMessage
		Outbounds          []struct{ Tag string }
	}
	if json.Unmarshal(config, &envelope) != nil {
		cancel()
		return nil, errors.New("bad engine configuration")
	}
	var instance *core.Instance
	var nova *novalink.Client
	var profile novalink.Config
	var free *telegram.Client
	var services telegram.Services
	if envelope.Telegram != nil {
		var fields map[string]json.RawMessage
		var cfg struct {
			Endpoint string
			Services telegram.Services
			Seed     []byte
			Tag      string
		}
		if json.Unmarshal(config, &fields) != nil || len(fields) != 1 || json.Unmarshal(envelope.Telegram, &cfg) != nil || !tagFormat.MatchString(cfg.Tag) {
			cancel()
			return nil, errors.New("invalid Telegram profile")
		}
		var err error
		if !cfg.Services.Valid() {
			cancel()
			return nil, errors.New("invalid service policy")
		}
		services = cfg.Services
		free, err = telegram.NewClient(cfg.Endpoint, cfg.Seed)
		if err != nil {
			cancel()
			return nil, err
		}
		profile.Tag = cfg.Tag
	} else if envelope.NovaLink != nil {
		var fields map[string]json.RawMessage
		if json.Unmarshal(config, &fields) != nil || len(fields) != 1 || json.Unmarshal(envelope.NovaLink, &profile) != nil || !tagFormat.MatchString(profile.Tag) {
			cancel()
			return nil, errors.New("invalid Nova Link profile")
		}
		var err error
		nova, err = novalink.Connect(ctx, profile)
		if err != nil {
			cancel()
			return nil, err
		}
	} else {
		outbound, e := prepareOutbound(ctx, cancel, config)
		if e != nil {
			cancel()
			return nil, e
		}
		instance, e = core.StartInstance("json", outbound)
		if e != nil {
			cancel()
			return nil, errors.New("core configuration rejected")
		}
	}
	s := stack.New(stack.Options{NetworkProtocols: []stack.NetworkProtocolFactory{ipv4.NewProtocol, ipv6.NewProtocol}, TransportProtocols: []stack.TransportProtocolFactory{tcp.NewProtocol, udp.NewProtocol}})
	link := channel.New(256, 1280, "")
	t := &Tunnel{networkDNS: readNetworkDNS(), ctx: ctx, cancel: cancel, core: instance, nova: nova, tag: profile.Tag, stack: s, link: link}
	if instance != nil && (envelope.Routing != nil || envelope.DNS != nil) && len(envelope.Outbounds) > 0 {
		t.profile = profileRouting{primary: envelope.Outbounds[0].Tag, rules: envelope.Routing != nil, dns: envelope.DNS != nil}
	}
	t.telegram = free
	t.services = services
	if free != nil && len(services) > 0 {
		var err error
		t.serviceProxy, err = telegram.StartProxy(ctx, services, func(ctx context.Context, network, address string) (net.Conn, error) {
			host, _, e := net.SplitHostPort(address)
			if e != nil {
				return nil, e
			}
			return free.DialHTTPS(ctx, host)
		}, (&net.Dialer{}).DialContext)
		if err != nil {
			t.Stop()
			return nil, err
		}
	}
	if s.CreateNIC(1, link) != nil || s.SetSpoofing(1, true) != nil || s.SetPromiscuousMode(1, true) != nil {
		t.Stop()
		return nil, errors.New("network setup failed")
	}
	s.SetRouteTable([]tcpip.Route{{Destination: header.IPv4EmptySubnet, NIC: 1}, {Destination: header.IPv6EmptySubnet, NIC: 1}})
	tf := tcp.NewForwarder(s, 0, 128, func(r *tcp.ForwarderRequest) {
		// Complete releases the SYN segment that backs ID(). Copy it while valid.
		id := r.ID()
		var q waiter.Queue
		ep, err := r.CreateEndpoint(&q)
		r.Complete(err != nil)
		if err != nil {
			return
		}
		go t.relay(gonet.NewTCPConn(&q, ep), id, false)
	})
	uf := udp.NewForwarder(s, func(r *udp.ForwarderRequest) bool {
		var q waiter.Queue
		ep, err := r.CreateEndpoint(&q)
		if err != nil {
			return false
		}
		go t.relay(gonet.NewUDPConn(&q, ep), r.ID(), true)
		return true
	})
	s.SetTransportProtocolHandler(tcp.ProtocolNumber, tf.HandlePacket)
	s.SetTransportProtocolHandler(udp.ProtocolNumber, uf.HandlePacket)
	return t, nil
}
func (t *Tunnel) relay(local net.Conn, id stack.TransportEndpointID, datagram bool) {
	defer local.Close()
	g := t.generation()
	transport := "TCP"
	if datagram {
		transport = "UDP"
	}
	ip, ok := netip.AddrFromSlice(id.LocalAddress.AsSlice())
	if !ok {
		return
	}
	class := streamFlow
	if g.Enabled && id.LocalPort == 53 {
		class = resolverFlow
	} else if datagram {
		class = datagramFlow
	}
	started := time.Now()
	if !t.flows.acquire(g.ctx, class, g.Enabled) {
		if g.ctx.Err() == nil {
			d := decision{Transport: transport, Route: "blocked", Stage: "capacity", Failed: true,
				Family: addressFamily(ip), Address: ip.String()}
			t.begin(&d, id.LocalPort, "")
			d.started = started
			t.record(g, d)
		}
		return
	}
	defer t.flows.release(class)
	ctx, cancel := context.WithCancel(g.ctx)
	defer cancel()
	stop := context.AfterFunc(ctx, func() { local.Close() })
	defer stop()
	if class == resolverFlow {
		t.relayDNS(g, local, ip, id.LocalPort, datagram)
		return
	}
	var host string
	var prefix [][]byte
	var e error
	if g.Enabled && g.HasNames() && !g.IP(ip) {
		host, prefix, e = inspect(local, datagram)
		if e != nil {
			d := decision{Route: "blocked", Reason: "unknown", Transport: transport, Failed: true, Stage: "inspect", Family: addressFamily(ip), Address: ip.String()}
			t.begin(&d, id.LocalPort, "")
			t.record(g, d)
			return
		}
	}
	d := choose(g.Rules, ip, host, transport)
	if !g.Enabled && t.handlesProfileDNS(ip, id.LocalPort) {
		d.Reason = "xray-dns"
		// The iOS stub address is not the resolver chosen by the profile.
		d.Address = ""
	} else if !g.Enabled && t.profile.rules {
		// The provider can also route to freedom. A normal response is no
		// longer proof that the selected proxy carried this flow.
		d.Reason = "xray-profile"
	}
	t.begin(&d, id.LocalPort, host)
	d.Request = requestKind(prefix, datagram, host)
	replyFlag := t.flowReplyFlag(g, d, ip)
	remote, e := t.connect(ctx, g, ip, id.LocalPort, datagram, &d)
	if e != nil {
		return
	}
	defer remote.Close()
	stopRemote := context.AfterFunc(ctx, func() { remote.Close() })
	defer stopRemote()
	for _, p := range prefix {
		if ctx.Err() != nil {
			return
		}
		if _, e = remote.Write(p); e != nil {
			t.failed(g, d, "send", e)
			return
		}
	}
	// Preserve first-byte evidence even if the opening event has rolled out
	// of the ring or the user is looking at the errors-only view.
	var received atomic.Bool
	trackReply := datagram || d.Port == 5223 || d.Port == 443 || pushService(d) != ""
	failTransfer := func(stage string, err error) {
		event := d
		if trackReply {
			seen := received.Load()
			event.ReplySeen = &seen
		}
		t.failed(g, event, stage, err)
	}
	done := make(chan struct{}, 2)
	copyStream := func(to, from net.Conn) {
		defer func() { done <- struct{}{} }()
		if !datagram {
			var source io.Reader = from
			if from == local && len(prefix) == 0 {
				source = &firstRead{Reader: from, note: func(b []byte) { t.observeFirst(g, d, b, false) }}
			}
			if from == remote && (trackReply || (replyFlag != nil && !replyFlag.Load())) {
				source = &firstRead{Reader: from, note: func(_ []byte) {
					if replyFlag != nil {
						replyFlag.Store(true)
					}
					if !trackReply {
						return
					}
					received.Store(true)
					reply := d
					reply.Stage = "reply"
					t.record(g, reply)
				}}
			}
			n, err := io.Copy(to, source)
			if ctx.Err() == nil {
				if to == local && n == 0 && (err != nil || len(prefix) > 0 || d.Reason == "ip") {
					failTransfer("read", err)
				} else if err != nil && !errors.Is(err, net.ErrClosed) {
					if from == local {
						failTransfer("upload", err)
					} else {
						failTransfer("download", err)
					}
				}
			}
			return
		}
		pending := from == local && len(prefix) == 0
		b := make([]byte, 65535)
		for {
			local.SetReadDeadline(time.Now().Add(90 * time.Second))
			n, e := from.Read(b)
			if e != nil {
				if from == remote && ctx.Err() == nil && !errors.Is(e, net.ErrClosed) {
					failTransfer("read", e)
				}
				return
			}
			if from == remote && n > 0 && !received.Load() {
				if replyFlag != nil {
					replyFlag.Store(true)
				}
				received.Store(true)
			}
			if pending {
				pending = false
				t.observeFirst(g, d, b[:n], true)
			}
			if _, e = to.Write(b[:n]); e != nil {
				if ctx.Err() == nil && !errors.Is(e, net.ErrClosed) {
					if to == local {
						failTransfer("deliver", e)
					} else {
						failTransfer("send", e)
					}
				}
				return
			}
		}
	}
	go copyStream(local, remote)
	go copyStream(remote, local)
	select {
	case <-ctx.Done():
	case <-done:
	}
}
func (t *Tunnel) Input(data []byte) {
	if len(data) < 20 || len(data) > 1280 || t.ctx.Err() != nil {
		return
	}
	proto := header.IPv4ProtocolNumber
	switch data[0] >> 4 {
	case 4:
	case 6:
		proto = header.IPv6ProtocolNumber
	default:
		return
	}
	p := stack.NewPacketBuffer(stack.PacketBufferOptions{Payload: buffer.MakeWithData(append([]byte(nil), data...))})
	defer p.DecRef()
	t.link.InjectInbound(proto, p)
}
func (t *Tunnel) Read() []byte {
	p := t.link.ReadContext(t.ctx)
	if p == nil {
		return nil
	}
	defer p.DecRef()
	v := p.ToView()
	defer v.Release()
	return append([]byte(nil), v.AsSlice()...)
}
func (t *Tunnel) Stop() {
	t.once.Do(func() {
		t.cancel()
		if t.serviceProxy != nil {
			t.serviceProxy.Close()
		}
		t.stack.Close()
		t.link.Close()
		if t.nova != nil {
			t.nova.Close()
		} else if t.core != nil {
			t.core.Close()
		}
	})
}
