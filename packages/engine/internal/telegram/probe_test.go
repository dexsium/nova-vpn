package telegram

import (
	"context"
	"encoding/binary"
	"io"
	"net"
	"testing"
	"time"
)

func TestCheckDC(t *testing.T) {
	for _, test := range []string{"valid", "truncated", "wrong nonce", "cancel"} {
		t.Run(test, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(t.Context(), time.Second)
			defer cancel()
			a, b := net.Pipe()
			defer a.Close()
			go func() {
				defer b.Close()
				var req [42]byte
				if _, err := io.ReadFull(b, req[:]); err != nil {
					return
				}
				if test == "cancel" {
					cancel()
					io.Copy(io.Discard, b)
					return
				}
				reply := make([]byte, 101)
				reply[0] = 25
				binary.LittleEndian.PutUint32(reply[17:], 80)
				binary.LittleEndian.PutUint32(reply[21:], 0x05162463)
				copy(reply[25:], req[26:])
				if test == "wrong nonce" {
					reply[25] ^= 1
				}
				if test == "truncated" {
					reply = reply[:50]
				}
				b.Write(reply)
			}()
			charged, err := CheckDC(ctx, a)
			if test == "valid" {
				if err != nil || charged != 143 {
					t.Fatal("valid response rejected")
				}
			} else if err == nil || charged != 0 {
				t.Fatal("invalid response accepted")
			}
		})
	}
}
