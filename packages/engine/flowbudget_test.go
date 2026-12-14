package engine

import (
	"context"
	"encoding/json"
	"net"
	"net/netip"
	"testing"
	"time"

	"golang.org/x/net/dns/dnsmessage"
	"gvisor.dev/gvisor/pkg/tcpip"
	"gvisor.dev/gvisor/pkg/tcpip/stack"
)

func TestBudgetReservesAndDrain(t *testing.T) {
	var b flowBudget
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	for i := 0; i < maxFlows-2*reservedFlows; i++ {
		if !b.acquire(ctx, datagramFlow, true) {
			t.Fatal("premature UDP rejection")
		}
	}
	if b.fits(datagramFlow, true) {
		t.Fatal("UDP consumed reserve")
	}
	for i := 0; i < reservedFlows; i++ {
		if !b.acquire(ctx, streamFlow, true) || !b.acquire(ctx, resolverFlow, true) {
			t.Fatal("lost TCP or DNS reserve")
		}
	}
	for _, c := range []flowClass{datagramFlow, resolverFlow, streamFlow} {
		if b.fits(c, true) || b.fits(c, false) {
			t.Fatal("exceeded extension limit")
		}
	}
	queued := make(chan bool, 1)
	go func() { queued <- b.acquire(ctx, streamFlow, true) }()
	for {
		b.mu.Lock()
		waiting := b.waiting
		b.mu.Unlock()
		if waiting > 0 {
			break
		}
		if ctx.Err() != nil {
			t.Fatal("did not queue")
		}
		time.Sleep(time.Millisecond)
	}
	b.release(datagramFlow)
	if !<-queued {
		t.Fatal("released slot not reused")
	}
	cancelled, stop := context.WithCancel(ctx)
	go func() { queued <- b.acquire(cancelled, streamFlow, true) }()
	stop()
	if <-queued || b.waiting != 0 {
		t.Fatal("cancelled admission")
	}
}

func TestBudgetFullTunnel(t *testing.T) {
	var b flowBudget
	for i := 0; i < maxFlows; i++ {
		if !b.acquire(context.Background(), streamFlow, false) {
			t.Fatal(i)
		}
	}
	if b.acquire(context.Background(), datagramFlow, false) {
		t.Fatal("exceeded budget")
	}
	for i := 0; i < maxFlows; i++ {
		b.release(streamFlow)
	}
	if !b.fits(datagramFlow, true) {
		t.Fatal("leaked slots")
	}
}

func TestSplitBurstDNSAndTCP(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	tunnel := &Tunnel{ctx: ctx}
	if !tunnel.PrepareRules([]byte(`{"version":1,"enabled":true,"domains":["example.com"],"ips":[]}`)) || !tunnel.CommitRules(1) {
		t.Fatal("setup")
	}
	// Fill the ordinary UDP budget. A burst of 16 simultaneous fresh
	// source ports must still get DNS answers and leave room for TCP.
	for i := 0; i < maxFlows-2*reservedFlows; i++ {
		if !tunnel.flows.acquire(ctx, datagramFlow, true) {
			t.Fatal("UDP")
		}
	}
	tunnel.dialDirect = func(ctx context.Context, network string, to netip.AddrPort, index int) (net.Conn, error) {
		if network != "udp" || to != netip.AddrPortFrom(novaDNS4, 53) {
			return nil, net.ErrClosed
		}
		client, server := net.Pipe()
		go func() {
			defer server.Close()
			wire, e := dnsFrame(server, true)
			if e != nil {
				return
			}
			wire[2] |= 128
			server.Write(wire)
		}()
		return client, nil
	}
	id := stack.TransportEndpointID{LocalAddress: tcpip.AddrFrom4(novaDNS4.As4()), LocalPort: 53}
	q := dnsmessage.Question{Name: dnsmessage.MustNewName("shop.example.net."), Type: dnsmessage.TypeA, Class: dnsmessage.ClassINET}
	done := make(chan struct{}, reservedFlows)
	peers := make([]net.Conn, reservedFlows)
	for i := range peers {
		local, peer := net.Pipe()
		defer peer.Close()
		peers[i] = peer
		peer.SetDeadline(time.Now().Add(2 * time.Second))
		go func() { tunnel.relay(local, id, true); done <- struct{}{} }()
		msg := dnsmessage.Message{Header: dnsmessage.Header{ID: uint16(i)}, Questions: []dnsmessage.Question{q}}
		wire, _ := msg.Pack()
		if _, e := peer.Write(wire); e != nil {
			t.Fatal(e)
		}
	}
	for i := 0; i < reservedFlows; i++ {
		if !tunnel.flows.acquire(ctx, streamFlow, true) {
			t.Fatal("starved TCP")
		}
	}
	for i, peer := range peers {
		reply, e := dnsFrame(peer, true)
		if e != nil || !validDNS(reply, true, uint16(i), q) {
			t.Fatalf("DNS %d %v", i, e)
		}
	}
	for range peers {
		select {
		case <-done:
		case <-time.After(2 * time.Second):
			t.Fatal("idle DNS mapping retained")
		}
	}
	if tunnel.flows.active[resolverFlow] != 0 {
		t.Fatal("DNS budget leaked")
	}
	var journal struct{ Events []decision }
	if json.Unmarshal(tunnel.RouteJournal(0), &journal) != nil || len(journal.Events) != reservedFlows {
		t.Fatal("journal")
	}
	for _, d := range journal.Events {
		if d.Failed || d.Route != "direct" || d.Host != "shop.example.net" {
			t.Fatal(d)
		}
	}
}

func TestBudgetRejectedFlowAddress(t *testing.T) {
	tunnel := &Tunnel{ctx: context.Background()}
	for i := 0; i < maxFlows; i++ {
		tunnel.flows.acquire(tunnel.ctx, streamFlow, false)
	}
	local, peer := net.Pipe()
	defer peer.Close()
	ip := netip.MustParseAddr("2001:db8::23")
	tunnel.relay(local, stack.TransportEndpointID{LocalAddress: tcpip.AddrFrom16(ip.As16()), LocalPort: 443}, true)
	var log struct{ Events []decision }
	if json.Unmarshal(tunnel.RouteJournal(0), &log) != nil || len(log.Events) != 1 {
		t.Fatal("journal")
	}
	d := log.Events[0]
	if !d.Failed || d.Stage != "capacity" || d.Address != ip.String() || d.Transport != "UDP" || d.Port != 443 || d.Host != "" {
		t.Fatal(d)
	}
}
