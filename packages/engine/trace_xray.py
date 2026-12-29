"""Build a disposable engine with diagnostics in a verified, pinned Xray copy."""
import json
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile

engine = Path(__file__).resolve().parent
cache = engine.parents[1] / ".cache"
cache.mkdir(exist_ok=True)
work = Path(tempfile.mkdtemp(prefix="trace-", dir=cache))
module = "github.com/xtls/xray-core"
meta = json.loads(subprocess.check_output(["go", "mod", "download", "-json", module], cwd=engine))
if meta["Version"] != "v1.260327.0" or f'{module} {meta["Version"]} {meta["Sum"]}' not in (engine / "go.sum").read_text():
    raise RuntimeError("Review dial hooks for this Xray version")
shutil.copytree(engine, work / "engine")
shutil.copytree(meta["Dir"], work / "xray", copy_function=shutil.copyfile)
base = work / "xray/transport/internet"

def change(path, old, new):
    path = base / path
    src = path.read_text(encoding="utf-8")
    if src.count(old) != 1:
        raise RuntimeError(f"Unexpected Xray source: {path} {old}")
    path.write_text(src.replace(old,new), encoding="utf-8")

# Only the explicit HTTPS probe supplies this per-context callback. No global
# observer, endpoint arguments or raw error logs.
change("dialer.go", "return dialer(ctx, dest, streamSettings)", '''
        done := NovaObserve(ctx, "transport")
        conn, err := dialer(ctx, dest, streamSettings)
        done(err)
        return conn, err''')
change("dialer.go", "sockopt *SocketConfig) (net.Conn, error) {\n\tvar src net.Address",
       '''sockopt *SocketConfig) (novaConn net.Conn, novaErr error) {
    if dest.Network == net.Network_TCP {
        done := NovaObserve(ctx, "tcp")
        defer func(){done(novaErr)}()
    }
    var src net.Address''')
with (base/"dialer.go").open("a",encoding="utf-8") as file:
    file.write("""
func NovaObserve(ctx context.Context, stage string) func(error) {
    if observe,ok := ctx.Value(struct{ NovaXrayTrace int }{1}).(func(string)func(error)); ok {
        return observe(stage)
    }
    return func(error){}
}
""")

change("tcp/dialer.go", "if fingerprint := tls.GetFingerprint", 'done := internet.NovaObserve(ctx, "tls")\n\t\tif fingerprint := tls.GetFingerprint')
change("tcp/dialer.go", "if err != nil {\n\t\t\tif isFromMitmVerify", "done(err)\n\t\tif err != nil {\n\t\t\tif isFromMitmVerify")
change("tcp/dialer.go", "if conn, err = reality.UClient(conn, config, ctx, dest); err != nil {", '''
        done := internet.NovaObserve(ctx, "reality")
        conn, err = reality.UClient(conn, config, ctx, dest)
        done(err)
        if err != nil {''')
change("splithttp/dialer.go", "return reality.UClient(conn, realityConfig, ctxInner, dest)", '''
            done := internet.NovaObserve(ctxInner, "reality")
            c, err := reality.UClient(conn, realityConfig, ctxInner, dest)
            done(err)
            return c,err''')
for path, ctx, call in [
    ("splithttp/dialer.go", "ctxInner", "conn.(*tls.UConn).HandshakeContext(ctxInner)"),
    ("websocket/dialer.go", "ctx", "cn.WebsocketHandshakeContext(ctx)"),
    ("httpupgrade/dialer.go", "ctx", "conn.(*tls.UConn).WebsocketHandshakeContext(ctx)"),
]:
    change(path, "if err := "+call+"; err != nil {",
           'done := internet.NovaObserve('+ctx+', "tls")\nhandshakeErr := '+call+'\ndone(handshakeErr)\nif err := handshakeErr; err != nil {')

# WebSocket is exposed to Xray as a byte stream. Its normal close frame must
# become EOF, otherwise VLESS interrupts its downlink pipe and discards buffered
# response bytes. Preserve abnormal closes and payload returned together with EOF.
change("websocket/connection.go", '''reader, err := c.getReader()
		if err != nil {
			return 0, err
		}''', '''reader, err := c.getReader()
		if err != nil {
			if websocket.IsCloseError(err, websocket.CloseNormalClosure, websocket.CloseGoingAway) {
				return 0, io.EOF
			}
			return 0, err
		}''')
change("websocket/connection.go", '''if errors.Cause(err) == io.EOF {
			c.reader = nil
			continue
		}''', '''if errors.Cause(err) == io.EOF {
			c.reader = nil
			if nBytes > 0 { return nBytes, nil }
			continue
		}''')
ws_test = base / "websocket/nova_stream_test.go"
ws_test.parent.chmod(ws_test.parent.stat().st_mode | stat.S_IWUSR)
ws_test.write_text('''package websocket
import (
 "io"
 "net/http"
 "net/http/httptest"
 "strings"
 "testing"
 "time"
 ws "github.com/gorilla/websocket"
)
func TestNovaWebSocketStreamClose(t *testing.T){
 for _,code:=range []int{ws.CloseNormalClosure,ws.CloseGoingAway,ws.CloseAbnormalClosure}{
  t.Run(string(rune(code)),func(t *testing.T){
   server:=httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){
    raw,e:=(&ws.Upgrader{}).Upgrade(w,r,nil);if e!=nil{return};defer raw.Close()
    raw.WriteMessage(ws.BinaryMessage,[]byte("complete response"))
    if code!=ws.CloseAbnormalClosure{raw.WriteControl(ws.CloseMessage,ws.FormatCloseMessage(code,""),time.Now().Add(time.Second))}
   }));defer server.Close()
   raw,_,err:=ws.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL,"http"),nil);if err!=nil{t.Fatal(err)}
   stream:=NewConnection(raw,raw.RemoteAddr(),nil,0);defer stream.Close()
   data,err:=io.ReadAll(stream)
   if string(data)!="complete response"{t.Fatal("payload lost")}
   if code==ws.CloseAbnormalClosure {if err==nil{t.Fatal("abnormal close became success")}} else if err!=nil{t.Fatal("normal stream close discarded the response",err)}
  })
 }
}
type novaEOFPayload struct{}
func(novaEOFPayload)Read(b []byte)(int,error){return copy(b,[]byte("end")),io.EOF}
func TestNovaWebSocketEOFPayload(t *testing.T){
 c:=&connection{reader:novaEOFPayload{}};b:=make([]byte,16);n,err:=c.Read(b)
 if n!=3||string(b[:n])!="end"||err!=nil{t.Fatal("EOF payload lost",n,err)}
}
''',encoding="utf-8")

# Bound retries for manual ping connections only. Ordinary traffic and
# health checks retain Xray's original strategy and delay for each protocol.
retry = work / "xray/common/retry/novaping.go"
# copytree preserves the read-only directory modes of the Go module cache
# on macOS. Only the private work copy needs to accept a new source file.
retry.parent.chmod(retry.parent.stat().st_mode | stat.S_IWUSR)
retry.write_text("""package retry

import "context"

func NovaDial(ctx context.Context, delay uint32, dial func() error) error {
    if run, ok := ctx.Value(struct{ NovaPingRetry int }{1}).(func(context.Context, func() error) error); ok {
        return run(ctx, dial)
    }
    return ExponentialBackoff(5, delay).On(dial)
}
""", encoding="utf-8")
for client, delay in [
    ("vless/outbound/outbound.go", 200),
    ("vmess/outbound/outbound.go", 200),
    ("trojan/client.go", 100),
    ("shadowsocks/client.go", 100),
]:
    change(work / "xray/proxy" / client,
           f"retry.ExponentialBackoff(5, {delay}).On(func() error {{",
           f"retry.NovaDial(ctx, {delay}, func() error {{")

subprocess.run(["go","mod","edit","-replace="+module+"=../xray"],cwd=work/"engine",check=True)
print((work/"engine").as_posix())
