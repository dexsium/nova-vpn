package main

import (
	"crypto/sha256"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"io"
	tg "nova.local/engine/internal/telegram"
	"os"
	"path/filepath"
	"sync"
	"time"
	_ "time/tzdata"
)

var moscow = func() *time.Location {
	tz, err := time.LoadLocation("Europe/Moscow")
	if err != nil {
		panic(err)
	}
	return tz
}()

type ledger struct {
	mu  sync.Mutex
	dir string
	now func() time.Time
}

func (l *ledger) window() (string, int64) {
	d := l.now().In(moscow)
	return d.Format("2006-01-02"), time.Date(d.Year(), d.Month(), d.Day()+1, 0, 0, 0, 0, moscow).Unix()
}

// Serialize the read-modify-write across both directions and every stream.
// Write the new high-water mark durably before authorizing any forwarded byte.
// On a failed disk operation or corrupt record, forward nothing.
func (l *ledger) take(key [32]byte, want int) (tg.Status, int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	day, end := l.window()
	digest := sha256.Sum256(append([]byte(day), key[:]...))
	name := filepath.Join(l.dir, day+"-"+hex.EncodeToString(digest[:]))
	var buf [8]byte
	s := tg.Status{Reset: end}
	prev, err := os.ReadFile(name)
	if err == nil {
		if len(prev) != len(buf) {
			return s, 0, errors.New("bad counter")
		}
		s.Used = binary.BigEndian.Uint64(prev)
	} else if !os.IsNotExist(err) {
		return s, 0, err
	}
	if s.Used >= tg.Limit {
		return s, 0, tg.ErrLimit
	}
	if want <= 0 {
		return s, 0, nil
	}
	n := min(want, tg.Limit-int(s.Used))
	s.Used += uint64(n)
	binary.BigEndian.PutUint64(buf[:], s.Used)
	tmp, err := os.CreateTemp(l.dir, ".pending-")
	if err != nil {
		return s, 0, err
	}
	defer os.Remove(tmp.Name())
	_, err = tmp.Write(buf[:])
	if err == nil {
		err = tmp.Sync()
	}
	closeErr := tmp.Close()
	if err != nil {
		return s, 0, err
	}
	if closeErr != nil {
		return s, 0, closeErr
	}
	if err = os.Rename(tmp.Name(), name); err != nil {
		return s, 0, err
	}
	if err = syncDirectory(l.dir); err != nil {
		return s, 0, err
	}
	return s, n, nil
}

func (l *ledger) clean() {
	l.mu.Lock()
	defer l.mu.Unlock()
	entries, _ := os.ReadDir(l.dir)
	today, _ := l.window()
	for _, f := range entries {
		name := f.Name()
		if f.IsDir() || len(name) != 75 || name[10] != '-' || name[:10] >= today {
			continue
		}
		if _, err := time.Parse("2006-01-02", name[:10]); err != nil {
			continue
		}
		if _, err := hex.DecodeString(name[11:]); err == nil {
			_ = os.Remove(filepath.Join(l.dir, name))
		}
	}
}

func (l *ledger) copy(key [32]byte, to io.Writer, from io.Reader, touch func()) {
	buf := make([]byte, 32*1024)
	for {
		read, err := from.Read(buf)
		if read > 0 {
			_, n, e := l.take(key, read)
			if e != nil || n == 0 {
				return
			}
			touch()
			if written, e := to.Write(buf[:n]); e != nil || written != n || n < read {
				return
			}
		}
		if err != nil {
			return
		}
	}
}
