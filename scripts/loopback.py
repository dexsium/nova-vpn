"""Isolated Xray data path. Credentials exist only in process memory."""
import json, secrets, socket, subprocess, sys, time, uuid
from contextlib import ExitStack
from concurrent.futures import ThreadPoolExecutor

HOST = "127.0.0.1"

def read_exact(sock):
    data = b""
    while len(data) < 32:
        part = sock.recv(32 - len(data))
        if not part:
            raise EOFError
        data += part
    return data

def bind(stack, kind):
    sock = stack.enter_context(socket.socket(socket.AF_INET, kind))
    sock.bind((HOST, 0))
    sock.settimeout(5)
    return sock

def free_port():
    with ExitStack() as stack:
        return bind(stack, socket.SOCK_STREAM).getsockname()[1]

def run(engine, proto, udp):
    with ExitStack() as stack:
        kind = socket.SOCK_DGRAM if udp else socket.SOCK_STREAM
        echo = bind(stack, kind)
        if not udp:
            echo.listen()
        target = echo.getsockname()[1]
        entry, remote = free_port(), free_port()
        network = "udp" if udp else "tcp"
        def responder():
            if udp:
                data, peer = echo.recvfrom(1024)
                echo.sendto(data, peer)
            else:
                conn, _ = echo.accept()
                with conn:
                    conn.settimeout(4)
                    conn.sendall(read_exact(conn))

        server = {"address":HOST,"port":remote}
        if proto in ("vless","vmess"):
            user = {"id":str(uuid.uuid4())}
            incoming = {"clients":[user]}
            if proto == "vless":
                incoming["decryption"] = "none"
                user = dict(user, encryption="none")
            outgoing = {"vnext":[dict(server,users=[user])]}
        else:
            auth = {"password":secrets.token_hex(24)}
            incoming = {"clients":[auth]}
            if proto == "shadowsocks":
                auth["method"] = "aes-256-gcm"
                incoming = dict(auth,network="tcp,udp")
            outgoing = {"servers":[dict(server,**auth)]}
        config = {
            "log":{"loglevel":"error"},
            "inbounds":[
                {"tag":"local","listen":HOST,"port":entry,"protocol":"dokodemo-door",
                 "settings":{"address":HOST,"port":target,"network":network}},
                {"tag":"peer","listen":HOST,"port":remote,"protocol":proto,"settings":incoming}],
            "outbounds":[{"tag":"via","protocol":proto,"settings":outgoing},
                         {"tag":"exit","protocol":"freedom","settings":{"redirect":f"{HOST}:{target}"}}],
            "routing":{"rules":[{"type":"field","inboundTag":["peer"],"outboundTag":"exit"},
                                {"type":"field","inboundTag":["local"],"outboundTag":"via"}]}}
        proc = stack.enter_context(subprocess.Popen([engine,"run","-c","stdin:"],
                                   stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT))
        stack.callback(lambda: proc.kill() if proc.poll() is None else None)
        proc.stdin.write(json.dumps(config).encode())
        proc.stdin.close()
        time.sleep(0.8)
        if proc.poll() is not None:
            raise RuntimeError("Xray failed to start")
        pool = stack.enter_context(ThreadPoolExecutor(1))
        job = pool.submit(responder)
        test = bind(stack,kind)
        test.connect((HOST, entry))
        challenge = secrets.token_bytes(32)
        test.sendall(challenge)
        response = test.recv(1024) if udp else read_exact(test)
        if response != challenge:
            raise ValueError("echo mismatch")
        job.result()

if __name__ == "__main__":
    failed = 0
    for protocol in ("vless","vmess","trojan","shadowsocks"):
        for udp in (False,True):
            try:
                run(sys.argv[1],protocol,udp)
                result = "OK"
            except Exception as error:
                failed += 1
                result = type(error).__name__
            print(protocol,"udp" if udp else "tcp",result,flush=True)
    sys.exit(failed)
