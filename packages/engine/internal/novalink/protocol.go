// Package novalink implements Nova Link v1 over authenticated QUIC streams.
// The mobile endpoint only dials a configured TURN/TLS relay.
package novalink

import (
	"context"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"io"
	"net"
	"time"

	quic "github.com/apernet/quic-go"
)

const protocol = "nova-link/1"
const serverName = "gateway.nova.invalid"
const maxUDP = 65507

var errFrame = errors.New("invalid Nova Link frame")
var errDenied = errors.New("Nova Link request denied")

func settings() *quic.Config {
	return &quic.Config{MaxIncomingStreams: 128, MaxIncomingUniStreams: -1,
		InitialPacketSize: 1200, DisablePathMTUDiscovery: true, HandshakeIdleTimeout: 7 * time.Second,
		MaxIdleTimeout: 45 * time.Second, KeepAlivePeriod: 15 * time.Second,
		InitialStreamReceiveWindow: 64 << 10, MaxStreamReceiveWindow: 512 << 10,
		InitialConnectionReceiveWindow: 512 << 10, MaxConnectionReceiveWindow: 4 << 20}
}
func serverTLS(cert tls.Certificate) *tls.Config {
	return &tls.Config{Certificates: []tls.Certificate{cert}, NextProtos: []string{protocol}, MinVersion: tls.VersionTLS13}
}

// One stream per destination. Lengths are big endian. UDP preserves message boundaries.
type flow struct {
	*quic.Stream
	parent *quic.Conn
	udp    bool
}

func (f *flow) LocalAddr() net.Addr  { return f.parent.LocalAddr() }
func (f *flow) RemoteAddr() net.Addr { return f.parent.RemoteAddr() }
func (f *flow) Close() error         { f.CancelRead(0); return f.Stream.Close() }
func (f *flow) Read(b []byte) (int, error) {
	if !f.udp {
		return f.Stream.Read(b)
	}
	var size [2]byte
	if _, e := io.ReadFull(f.Stream, size[:]); e != nil {
		return 0, e
	}
	n := int(binary.BigEndian.Uint16(size[:]))
	if n > len(b) || n > maxUDP {
		return 0, errFrame
	}
	return io.ReadFull(f.Stream, b[:n])
}
func (f *flow) Write(b []byte) (int, error) {
	if f.udp {
		if len(b) > maxUDP {
			return 0, errFrame
		}
		var size [2]byte
		binary.BigEndian.PutUint16(size[:], uint16(len(b)))
		if _, e := f.Stream.Write(size[:]); e != nil {
			return 0, e
		}
	}
	return f.Stream.Write(b)
}

func open(ctx context.Context, conn *quic.Conn, network, address string) (net.Conn, error) {
	if (network != "tcp" && network != "udp") || len(address) < 3 || len(address) > 260 {
		return nil, errFrame
	}
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	stream, err := conn.OpenStreamSync(ctx)
	if err != nil {
		return nil, err
	}
	f := &flow{Stream: stream, parent: conn, udp: network == "udp"}
	deadline, _ := ctx.Deadline()
	f.SetDeadline(deadline)
	stop := context.AfterFunc(ctx, func() { stream.CancelRead(1); stream.CancelWrite(1) })
	kind := byte(1)
	if f.udp {
		kind = 2
	}
	header := binary.BigEndian.AppendUint16([]byte{kind}, uint16(len(address)))
	_, err = stream.Write(append(header, address...))
	var reply [1]byte
	if err == nil {
		_, err = io.ReadFull(stream, reply[:])
	}
	if !stop() || ctx.Err() != nil || err != nil || reply[0] != 0 {
		f.Close()
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		if err != nil {
			return nil, err
		}
		return nil, errDenied
	}
	f.SetDeadline(time.Time{})
	return f, nil
}
