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
	"runtime"
	"runtime/debug"
	"sync"
	"sync/atomic"
	"time"
)

type Tunnel struct {
	physical   atomic.Int64
	dialDirect directDial
	dnsMu      sync.RWMutex
	networkDNS []netip.Addr
	routes     routeState
	ctx        context.Context
	cancel     context.CancelFunc
	core       *core.Instance
	nova       *novalink.Client
	tag        string
	link       *channel.Endpoint
	stack      *stack.Stack
	once       sync.Once
	slots      chan struct{}
}

func Start(config []byte) (*Tunnel, error) {
	if runtime.GOOS == "ios" {
		// Leave room for the extension, packet buffers and Objective-C objects.
		debug.SetMemoryLimit(24 << 20)
		debug.SetGCPercent(40)
	}
	ctx, cancel := context.WithCancel(context.Background())
	var envelope struct{ NovaLink json.RawMessage }
	if json.Unmarshal(config, &envelope) != nil {
		cancel()
		return nil, errors.New("bad engine configuration")
	}
	var instance *core.Instance
	var nova *novalink.Client
	var profile novalink.Config
	if envelope.NovaLink != nil {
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
	t := &Tunnel{networkDNS: readNetworkDNS(), ctx: ctx, cancel: cancel, core: instance, nova: nova, tag: profile.Tag, stack: s, link: link, slots: make(chan struct{}, 128)}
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
	select {
	case t.slots <- struct{}{}:
		defer func() { <-t.slots }()
	default:
		return
	}
	g := t.generation()
	ctx, cancel := context.WithCancel(g.ctx)
	defer cancel()
	stop := context.AfterFunc(ctx, func() { local.Close() })
	defer stop()
	ip, ok := netip.AddrFromSlice(id.LocalAddress.AsSlice())
	if !ok {
		return
	}
	if g.Enabled && id.LocalPort == 53 {
		t.relayDNS(g, local, ip, id.LocalPort, datagram)
		return
	}
	transport := "TCP"
	if datagram {
		transport = "UDP"
	}
	var host string
	var prefix [][]byte
	var e error
	if g.Enabled && g.HasNames() && !g.IP(ip) {
		host, prefix, e = inspect(local, datagram)
		if e != nil {
			t.record(g, decision{Route: "blocked", Reason: "unknown", Transport: transport, Failed: true})
			return
		}
	}
	d := choose(g.Rules, ip, host, transport)
	remote, e := t.connect(ctx, g, ip, id.LocalPort, datagram, d)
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
			d.Failed = true
			t.record(g, d)
			return
		}
	}
	done := make(chan struct{}, 2)
	copyStream := func(to, from net.Conn) {
		defer func() { done <- struct{}{} }()
		if !datagram {
			n, err := io.Copy(to, from)
			if to == local && n == 0 && ctx.Err() == nil && (err != nil || len(prefix) > 0 || d.Reason == "ip") {
				failed := d
				failed.Failed = true
				failed.Detail = failureKind(err)
				t.record(g, failed)
			}
			return
		}
		b := make([]byte, 65535)
		for {
			local.SetReadDeadline(time.Now().Add(90 * time.Second))
			n, e := from.Read(b)
			if e != nil {
				return
			}
			if _, e = to.Write(b[:n]); e != nil {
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
		t.stack.Close()
		t.link.Close()
		if t.nova != nil {
			t.nova.Close()
		} else {
			t.core.Close()
		}
	})
}
