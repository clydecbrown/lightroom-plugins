#!/usr/bin/env python3
"""fake_lrc.py: stands in for the plug-in's two LrSocket listeners, to test bridge.py without Lightroom.

Listens on the plug-in's `send` port (the bridge reads from it) and `receive` port (the bridge writes to it).
Reads commands on stdin, one per line: a JSON snapshot is sent to the bridge; `quit` exits. Lines the bridge writes
are printed as `< ...`. Standard library only; run with `python3 -I`.
"""
import socket
import sys
import threading
import time


def main():
    send_port, recv_port = int(sys.argv[1]), int(sys.argv[2])
    tx = {}

    def accept_send():
        s = socket.socket()
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("127.0.0.1", send_port))
        s.listen(1)
        while True:
            tx["c"], _ = s.accept()
            print("# bridge connected to send port", flush=True)

    def accept_recv():
        s = socket.socket()
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("127.0.0.1", recv_port))
        s.listen(1)
        while True:
            c, _ = s.accept()
            print("# bridge connected to receive port", flush=True)
            buf = b""
            while True:
                d = c.recv(65536)
                if not d:
                    break
                buf += d
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    print(f"< {time.time():.4f} {line.decode()}", flush=True)

    threading.Thread(target=accept_send, daemon=True).start()
    threading.Thread(target=accept_recv, daemon=True).start()
    for line in sys.stdin:
        line = line.strip()
        if line == "quit":
            break
        if line.startswith("sleep "):
            time.sleep(float(line.split()[1]))
        elif line and "c" in tx:
            tx["c"].sendall((line + "\n").encode())
            print(f"> {time.time():.4f} {line}", flush=True)
        elif line:
            print("# no bridge connected yet", flush=True)
    time.sleep(0.3)


if __name__ == "__main__":
    main()
