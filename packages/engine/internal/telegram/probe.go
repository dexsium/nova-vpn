package telegram

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/binary"
	"io"
	"net"
	"time"
)

// CheckDC measures one unauthenticated MTProto exchange on an existing
// guest stream. Stop at resPQ, before account login or any user traffic.
// https://core.telegram.org/mtproto/samples-auth_key
func CheckDC(ctx context.Context, conn net.Conn) (uint64, error) {
	stop := context.AfterFunc(ctx, func() { conn.Close() })
	defer stop()
	req := make([]byte, 42)
	req[0], req[1] = 0xef, 10
	now := time.Now()
	id := uint64(now.Unix())<<32 | ((uint64(now.Nanosecond()) << 32) / 1e9 &^ 3)
	binary.LittleEndian.PutUint64(req[10:], id)
	binary.LittleEndian.PutUint32(req[18:], 20)
	binary.LittleEndian.PutUint32(req[22:], 0xbe7e8ef1)
	rand.Read(req[26:])
	if n, e := conn.Write(req); e != nil || n != len(req) {
		return 0, ErrService
	}
	var header [1]byte
	if _, err := io.ReadFull(conn, header[:]); err != nil || header[0] < 16 || header[0] > 126 {
		return 0, ErrService
	}
	response := make([]byte, int(header[0])*4)
	if _, err := io.ReadFull(conn, response); err != nil || binary.LittleEndian.Uint64(response) != 0 ||
		int(binary.LittleEndian.Uint32(response[16:])) != len(response)-20 ||
		binary.LittleEndian.Uint32(response[20:]) != 0x05162463 || !bytes.Equal(req[26:], response[24:40]) {
		return 0, ErrService
	}
	return uint64(len(req) + 1 + len(response)), nil
}
