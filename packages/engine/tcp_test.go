package engine

import (
	"bytes"
	"context"
	"io"
	"net"
	"net/netip"
	"sync"
	"testing"
	"time"

	"gvisor.dev/gvisor/pkg/buffer"
	"gvisor.dev/gvisor/pkg/tcpip"
	"gvisor.dev/gvisor/pkg/tcpip/adapters/gonet"
	"gvisor.dev/gvisor/pkg/tcpip/header"
	"gvisor.dev/gvisor/pkg/tcpip/link/channel"
	"gvisor.dev/gvisor/pkg/tcpip/network/ipv4"
	"gvisor.dev/gvisor/pkg/tcpip/network/ipv6"
	"gvisor.dev/gvisor/pkg/tcpip/stack"
	"gvisor.dev/gvisor/pkg/tcpip/transport/tcp"
)

// Feed real TCP handshakes into Tunnel.Input. Testing core.Dial alone bypasses
// the packet forwarder entirely and cannot catch its request-lifetime bugs.
func TestTCPPacketBridge(t *testing.T) {
	echo, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer echo.Close()
	go func() {
		for {
			c, err := echo.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				c.SetDeadline(time.Now().Add(5 * time.Second))
				io.Copy(c, c)
			}(c)
		}
	}()
	tunnel, err := Start([]byte(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"freedom","settings":{"redirect":"127.0.0.1:0"}}]}`))
	if err != nil {
		t.Fatal(err)
	}
	// Feed TEST-NET packets through gVisor. Translate to the loopback echo
	// service only at the physical socket boundary, never in the IP stack.
	tunnel.SetPhysicalInterface(41)
	tunnel.dialDirect = func(ctx context.Context, network string, dst netip.AddrPort, index int) (net.Conn, error) {
		if index != 41 || dst.Addr() != netip.MustParseAddr("192.0.2.2") {
			return nil, net.ErrClosed
		}
		return openDirect(ctx, network, netip.AddrPortFrom(netip.MustParseAddr("127.0.0.1"), dst.Port()), 0)
	}
	client := stack.New(stack.Options{
		NetworkProtocols:   []stack.NetworkProtocolFactory{ipv4.NewProtocol, ipv6.NewProtocol},
		TransportProtocols: []stack.TransportProtocolFactory{tcp.NewProtocol},
	})
	link := channel.New(256, 1280, "")
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	var pumps sync.WaitGroup
	defer func() {
		cancel()
		tunnel.Stop()
		pumps.Wait()
		client.Close()
		link.Close()
	}()
	if e := client.CreateNIC(1, link); e != nil {
		t.Fatal(e)
	}
	v4, v6 := header.IPv4ProtocolNumber, header.IPv6ProtocolNumber
	for _, a := range []tcpip.ProtocolAddress{
		{Protocol: v4, AddressWithPrefix: tcpip.AddrFrom4Slice(net.ParseIP("198.18.0.2").To4()).WithPrefix()},
		{Protocol: v6, AddressWithPrefix: tcpip.AddrFrom16Slice(net.ParseIP("fd72:6e6f:7661::2")).WithPrefix()},
	} {
		if e := client.AddProtocolAddress(1, a, stack.AddressProperties{}); e != nil {
			t.Fatal(e)
		}
	}
	client.SetRouteTable([]tcpip.Route{{Destination: header.IPv4EmptySubnet, NIC: 1}, {Destination: header.IPv6EmptySubnet, NIC: 1}})
	pumps.Add(2)
	go func() {
		defer pumps.Done()
		for {
			p := link.ReadContext(ctx)
			if p == nil {
				return
			}
			view := p.ToView()
			tunnel.Input(view.AsSlice())
			view.Release()
			p.DecRef()
		}
	}()
	go func() {
		defer pumps.Done()
		for {
			raw := tunnel.Read()
			if len(raw) == 0 {
				return
			}
			proto := v4
			if raw[0]>>4 == 6 {
				proto = v6
			}
			p := stack.NewPacketBuffer(stack.PacketBufferOptions{Payload: buffer.MakeWithData(raw)})
			link.InjectInbound(proto, p)
			p.DecRef()
		}
	}()
	for _, tc := range []struct {
		name  string
		ip    tcpip.Address
		proto tcpip.NetworkProtocolNumber
	}{
		{"IPv4", tcpip.AddrFrom4Slice(net.ParseIP("192.0.2.1").To4()), v4},
		{"IPv6", tcpip.AddrFrom16Slice(net.ParseIP("2001:db8::1")), v6},
		{"DirectIPv4NoDNS", tcpip.AddrFrom4([4]byte{192, 0, 2, 2}), v4},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tunnel.SetRouteNetwork(map[string]int{"IPv4": 1, "IPv6": 2, "DirectIPv4NoDNS": 2}[tc.name])
			if tc.name == "DirectIPv4NoDNS" {
				if !tunnel.PrepareRules([]byte(`{"version":1,"enabled":true,"domains":["example.com"],"ips":[]}`)) || !tunnel.CommitRules(1) {
					t.Fatal("setup")
				}
			}
			dst := tcpip.FullAddress{Addr: tc.ip, Port: uint16(echo.Addr().(*net.TCPAddr).Port)}
			for i := range 10 {
				conn, err := gonet.DialContextTCP(ctx, client, dst, tc.proto)
				if err != nil {
					t.Fatal(err)
				}
				if i == 0 && tunnel.HasReply() {
					conn.Close()
					t.Fatal("local handshake or previous path confirmed the VPN")
				}
				conn.SetDeadline(time.Now().Add(3 * time.Second))
				payload := bytes.Repeat([]byte{byte(i), 0x51, 0x71}, 1200)
				if _, err = conn.Write(payload); err != nil {
					conn.Close()
					t.Fatal(err)
				}
				reply := make([]byte, len(payload))
				_, err = io.ReadFull(conn, reply)
				if tc.name == "DirectIPv4NoDNS" && !bytes.Contains(tunnel.RouteStatus(), []byte("\"route\":\"direct\"")) {
					t.Fatal("wrong route")
				}
				conn.Close()
				if err != nil || !bytes.Equal(payload, reply) {
					t.Fatalf("round %d: TCP echo mismatch (%v)", i, err)
				}
				if tunnel.HasReply() != (tc.name != "DirectIPv4NoDNS") {
					t.Fatal("wrong VPN status after TCP response")
				}
			}
		})
	}
}
