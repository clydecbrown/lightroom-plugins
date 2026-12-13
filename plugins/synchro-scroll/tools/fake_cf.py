#!/usr/bin/env python3
"""fake_cf.py PORT TOKEN [--idle-after SECONDS]: a stand-in for Chromaforge's control port, for tests without the app.

JSON lines, one reply per request, ids echoed. `auth` checks the token; `engine.execute` answers library.state and
library.folders from canned data; `ui.inspect` returns a ~14 KB reply like the real one; anything else is an error.
With --idle-after it sends {"closed":"idle"} and hangs up that many seconds after a client connects. Standard library
only; run with `python3 -I`.
"""
import json
import socket
import sys
import threading
import time

STATE = {
    "selection": {"ids": ["p1"], "active": "p1"}, "source": {"kind": "all"}, "sourceLabel": "All Photographs",
    "libraryFolder": None, "filter": {},
}


def reply(req, token):
    method, params, rid = req.get("method"), req.get("params") or {}, req.get("id")
    if method == "auth":
        ok = params.get("token") == token
        return {"id": rid, "ok": True, "result": {"authenticated": True}} if ok else {"id": rid, "ok": False, "error": "wrong control token"}
    if method == "ui.inspect":
        return {"id": rid, "ok": True, "result": {"ui": {"module": "library", "view": "squareGrid"}, "pad": "x" * 13000}}
    if method == "engine.execute":
        cmd = params.get("command")
        if cmd == "library.state":
            return {"id": rid, "ok": True, "result": STATE}
        if cmd == "library.folders":
            return {"id": rid, "ok": True, "result": []}
        return {"id": rid, "ok": True, "result": {}}
    return {"id": rid, "ok": False, "error": f"unknown method `{method}`"}


def serve(conn, token, idle_after):
    if idle_after is not None:
        def hang_up():
            time.sleep(idle_after)
            try:
                conn.sendall(b'{"closed":"idle"}\n')
                conn.close()
            except OSError:
                pass
        threading.Thread(target=hang_up, daemon=True).start()
    buf = b""
    try:
        while True:
            data = conn.recv(65536)
            if not data:
                return
            buf += data
            while b"\n" in buf:
                line, buf = buf.split(b"\n", 1)
                try:
                    req = json.loads(line)
                except ValueError:
                    continue
                conn.sendall((json.dumps(reply(req, token)) + "\n").encode())
    except OSError:
        pass
    finally:
        conn.close()


def main():
    port, token = int(sys.argv[1]), sys.argv[2]
    idle_after = float(sys.argv[sys.argv.index("--idle-after") + 1]) if "--idle-after" in sys.argv else None
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", port))
    s.listen(4)
    print("listening", flush=True)
    while True:
        conn, _ = s.accept()
        threading.Thread(target=serve, args=(conn, token, idle_after), daemon=True).start()


if __name__ == "__main__":
    main()
