package engine

import (
	"bytes"
	"encoding/binary"
	"net"
	"testing"
	"time"

	"gvisor.dev/gvisor/pkg/tcpip"
	"gvisor.dev/gvisor/pkg/tcpip/header"
)

func TestDatagramBridge(t *testing.T) {
	echo, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer echo.Close()
	go func() {
		buf := make([]byte, 1024)
		n, addr, e := echo.ReadFrom(buf)
		if e == nil {
			echo.WriteTo(buf[:n], addr)
		}
	}()
	tunnel, err := Start([]byte(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"freedom","settings":{"redirect":"127.0.0.1:0"}}]}`))
	if err != nil {
		t.Fatal(err)
	}
	defer tunnel.Stop()
	data := []byte("Nova packetFlow check")
	packet := make([]byte, 28+len(data))
	ip := header.IPv4(packet)
	ip.Encode(&header.IPv4Fields{TotalLength: uint16(len(packet)), TTL: 64, Protocol: 17, SrcAddr: tcpip.AddrFrom4([4]byte{198, 18, 0, 2}), DstAddr: tcpip.AddrFrom4([4]byte{192, 0, 2, 1})})
	ip.SetChecksum(^ip.CalculateChecksum())
	binary.BigEndian.PutUint16(packet[20:], 32000)
	binary.BigEndian.PutUint16(packet[22:], uint16(echo.LocalAddr().(*net.UDPAddr).Port))
	binary.BigEndian.PutUint16(packet[24:], uint16(len(data)+8))
	copy(packet[28:], data)
	out := make(chan []byte, 1)
	go func() { out <- tunnel.Read() }()
	tunnel.Input(packet)
	select {
	case response := <-out:
		if len(response) < 28 || !bytes.Equal(response[28:], data) {
			t.Fatal("UDP payload mismatch")
		}
	case <-time.After(4 * time.Second):
		t.Fatal("no reply")
	}
	tunnel.Stop()
}

func TestRepeatedStop(t *testing.T) {
	for range 30 {
		tunnel, e := Start([]byte(`{"log":{"loglevel":"none"},"outbounds":[{"protocol":"blackhole"}]}`))
		if e != nil {
			t.Fatal(e)
		}
		done := make(chan struct{})
		go func() { tunnel.Read(); close(done) }()
		tunnel.Stop()
		select {
		case <-done:
		case <-time.After(time.Second):
			t.Fatal("blocked reader")
		}
	}
}
