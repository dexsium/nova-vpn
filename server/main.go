package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"fmt"
	_ "github.com/ncruces/go-sqlite3/driver"
	qr "github.com/skip2/go-qrcode"
	"io"
	"log"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

func secret() string         { var b [32]byte; rand.Read(b[:]); return hex.EncodeToString(b[:]) }
func digest(s string) string { return fmt.Sprintf("%x", sha256.Sum256([]byte(s))) }
func check(e error) {
	if e != nil {
		log.Fatal(e)
	}
}
func open(path string) *sql.DB {
	absolute, err := filepath.Abs(path)
	check(err)
	uri := url.URL{Path: filepath.ToSlash(absolute)}
	db, e := sql.Open("sqlite3", "file:"+uri.EscapedPath()+"?_pragma=foreign_keys(1)&_pragma=busy_timeout(5000)&_pragma=secure_delete(1)")
	check(e)
	db.SetMaxOpenConns(1)
	_, e = db.Exec(`PRAGMA journal_mode=WAL;
BEGIN IMMEDIATE;
CREATE TABLE IF NOT EXISTS pairs(hash TEXT PRIMARY KEY,expires INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS devices(id INTEGER PRIMARY KEY AUTOINCREMENT,hash TEXT UNIQUE NOT NULL);
CREATE TABLE IF NOT EXISTS sessions(id TEXT PRIMARY KEY,owner INTEGER REFERENCES devices ON DELETE CASCADE,expires INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS seen(owner INTEGER REFERENCES devices ON DELETE CASCADE,hash TEXT,expires INTEGER,PRIMARY KEY(owner,hash));
CREATE TABLE IF NOT EXISTS events(seq INTEGER PRIMARY KEY AUTOINCREMENT,sid TEXT REFERENCES sessions ON DELETE CASCADE,probe TEXT,phase TEXT,ts TEXT);
CREATE INDEX IF NOT EXISTS event_page ON events(sid,seq);
PRAGMA user_version=1;
COMMIT;`)
	check(e)
	return db
}
func clean(db *sql.DB) error {
	_, e := db.Exec("DELETE FROM pairs WHERE expires<=unixepoch();DELETE FROM sessions WHERE expires<=unixepoch();DELETE FROM seen WHERE expires<=unixepoch()")
	return e
}
func pair(db *sql.DB) string {
	s := secret()
	_, e := db.Exec("INSERT INTO pairs VALUES(?,unixepoch()+300)", digest(s))
	check(e)
	return s
}
func main() {
	path := os.Getenv("NOVA_DB")
	if path == "" {
		path = "nova.db"
	}
	db := open(path)
	defer db.Close()
	cmd := "serve"
	if len(os.Args) > 1 {
		cmd = os.Args[1]
	}
	switch cmd {
	case "pair":
		u, e := url.Parse(os.Getenv("NOVA_ORIGIN"))
		if e != nil || u.Scheme != "https" || u.Hostname() == "" || u.User != nil || u.Path != "" || u.RawQuery != "" || u.Fragment != "" {
			log.Fatal("Укажите NOVA_ORIGIN в формате https://имя")
		}
		b, e := json.Marshal(map[string]string{"origin": u.String(), "secret": pair(db)})
		check(e)
		q, e := qr.New(string(b), qr.Medium)
		check(e)
		fmt.Print(q.ToSmallString(false))
	case "list":
		rows, e := db.Query("SELECT id FROM devices")
		check(e)
		defer rows.Close()
		for rows.Next() {
			var id int
			check(rows.Scan(&id))
			fmt.Println(id)
		}
		check(rows.Err())
	case "revoke":
		if len(os.Args) != 3 {
			log.Fatal("revoke ID")
		}
		id, e := strconv.Atoi(os.Args[2])
		check(e)
		_, e = db.Exec("DELETE FROM devices WHERE id=?", id)
		check(e)
	case "clean":
		check(clean(db))
	case "serve":
		check(clean(db))
		ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
		defer cancel()
		srv := http.Server{Addr: "127.0.0.1:17891", Handler: handler(db), ReadTimeout: 5 * time.Second, WriteTimeout: 10 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 8192}
		done := make(chan struct{})
		go func() {
			defer close(done)
			t := time.NewTicker(time.Minute)
			defer t.Stop()
			for {
				select {
				case <-t.C:
					if clean(db) != nil {
						log.Print("Ошибка очистки")
					}
				case <-ctx.Done():
					c, cancel := context.WithTimeout(context.Background(), 12*time.Second)
					defer cancel()
					srv.Shutdown(c)
					return
				}
			}
		}()
		if e := srv.ListenAndServe(); e != http.ErrServerClosed {
			check(e)
		}
		<-done
	default:
		log.Fatal("serve | pair | list | revoke ID | clean")
	}
}

type input struct {
	Secret  string `json:"secret"`
	Session string `json:"session_id"`
	Probe   string `json:"probe_id"`
	Nonce   string `json:"nonce"`
}
type event struct {
	Seq   int64  `json:"seq"`
	Probe string `json:"probe_id"`
	Phase string `json:"phase"`
	Time  string `json:"ts"`
}

var valid = regexp.MustCompile("^[a-zA-Z0-9_-]{16,96}$")

func now() string { return time.Now().UTC().Format("2006-01-02T15:04:05.000Z") }

type obj = map[string]any

func handler(db *sql.DB) http.Handler {
	var mu sync.Mutex
	var minute int64
	var requests, pairs int
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Type", "application/json")
		fail := func(n int) { w.WriteHeader(n); io.WriteString(w, "{}") }
		send := func(v obj) error { return json.NewEncoder(w).Encode(v) }
		path := r.URL.Path
		key := r.Method + " " + path
		if key == "GET /healthz" {
			if db.Ping() != nil {
				fail(503)
				return
			}
			send(obj{"ok": true})
			return
		}
		mu.Lock()
		if m := time.Now().Unix() / 60; m != minute {
			minute = m
			requests = 0
			pairs = 0
		}
		requests++
		if path == "/v1/pair" {
			pairs++
		}
		blocked := requests > 600 || (path == "/v1/pair" && pairs > 12)
		mu.Unlock()
		if blocked {
			fail(429)
			return
		}
		var in input
		if r.Method == "POST" {
			d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
			d.DisallowUnknownFields()
			if d.Decode(&in) != nil || d.Decode(&struct{}{}) != io.EOF {
				fail(400)
				return
			}
		}
		tx, e := db.BeginTx(r.Context(), nil)
		if e != nil {
			fail(503)
			return
		}
		defer tx.Rollback()
		finish := func(v obj) {
			if tx.Commit() != nil {
				fail(503)
				return
			}
			send(v)
		}
		if key == "POST /v1/pair" {
			res, e := tx.Exec("DELETE FROM pairs WHERE hash=? AND expires>unixepoch()", digest(in.Secret))
			if e != nil {
				fail(503)
				return
			}
			if n, _ := res.RowsAffected(); n != 1 {
				fail(401)
				return
			}
			token := secret()
			if _, e = tx.Exec("INSERT INTO devices(hash) VALUES(?)", digest(token)); e != nil {
				fail(503)
				return
			}
			finish(obj{"token": token})
			return
		}
		var id int
		token, yes := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
		if !yes || tx.QueryRow("SELECT id FROM devices WHERE hash=?", digest(token)).Scan(&id) != nil {
			fail(401)
			return
		}
		if key == "DELETE /v1/device" {
			if _, e = tx.Exec("DELETE FROM devices WHERE id=?", id); e != nil {
				fail(503)
				return
			}
			finish(obj{"ok": true})
			return
		}
		if r.Method == "GET" && strings.HasPrefix(path, "/v1/observations/") {
			sid := strings.TrimPrefix(path, "/v1/observations/")
			if !valid.MatchString(sid) {
				fail(400)
				return
			}
			var found bool
			if e = tx.QueryRow("SELECT EXISTS(SELECT 1 FROM sessions WHERE id=? AND owner=? AND expires>unixepoch())", sid, id).Scan(&found); e != nil {
				fail(503)
				return
			}
			finish(obj{"session_seen": found})
			return
		}
		sid := in.Session
		if r.Method != "POST" {
			sid = strings.TrimSuffix(strings.TrimPrefix(path, "/v1/sessions/"), "/events")
		}
		if !valid.MatchString(sid) {
			fail(400)
			return
		}
		if key == "POST /v1/sessions" {
			_, e = tx.Exec("INSERT INTO sessions VALUES(?,?,unixepoch()+86400)", sid, id)
			if e != nil {
				fail(409)
				return
			}
			finish(obj{"server_time": now(), "retention_seconds": 86400, "sources": []string{"agent.http"}, "node_available": false, "udp_available": false})
			return
		}
		var expires int64
		if tx.QueryRow("SELECT expires FROM sessions WHERE id=? AND owner=? AND expires>unixepoch()", sid, id).Scan(&expires) != nil {
			fail(404)
			return
		}
		switch key {
		case "DELETE /v1/sessions/" + sid:
			if _, e = tx.Exec("DELETE FROM sessions WHERE id=?", sid); e != nil {
				fail(503)
				return
			}
			finish(obj{"ok": true})
		case "GET /v1/sessions/" + sid + "/events":
			var after int64
			if s := r.URL.Query().Get("after"); s != "" {
				after, e = strconv.ParseInt(s, 10, 64)
				if e != nil || after < 0 {
					fail(400)
					return
				}
			}
			rows, e := tx.Query("SELECT seq,probe,phase,ts FROM events WHERE sid=? AND seq>? ORDER BY seq LIMIT 101", sid, after)
			if e != nil {
				fail(503)
				return
			}
			defer rows.Close()
			items := []event{}
			for rows.Next() {
				var v event
				if rows.Scan(&v.Seq, &v.Probe, &v.Phase, &v.Time) != nil {
					fail(503)
					return
				}
				items = append(items, v)
			}
			if rows.Err() != nil {
				fail(503)
				return
			}
			more := len(items) > 100
			if more {
				items = items[:100]
			}
			if len(items) > 0 {
				after = items[len(items)-1].Seq
			}
			finish(obj{"events": items, "cursor": after, "has_more": more, "observation": "agent_http_only", "node_available": false})
		case "POST /v1/probe":
			if !valid.MatchString(in.Probe) || !valid.MatchString(in.Nonce) {
				fail(400)
				return
			}
			if _, e = tx.Exec("INSERT INTO seen VALUES(?,?,unixepoch()+86400)", id, digest(in.Nonce)); e != nil {
				fail(409)
				return
			}
			const add = "INSERT INTO events(sid,probe,phase,ts) VALUES(?,?,?,?)"
			received := now()
			for _, phase := range []string{"received", "write_started"} {
				if _, e = tx.Exec(add, sid, in.Probe, phase, now()); e != nil {
					fail(503)
					return
				}
			}
			if tx.Commit() != nil {
				fail(503)
				return
			}
			phase := "write_finished"
			if send(obj{"probe_id": in.Probe, "nonce": in.Nonce, "received": received, "server_time": now()}) != nil || http.NewResponseController(w).Flush() != nil {
				phase = "write_failed"
			}
			if _, e = db.Exec(add, sid, in.Probe, phase, now()); e != nil {
				log.Print("Событие записи недоступно")
			}
		default:
			fail(404)
		}
	})
}
