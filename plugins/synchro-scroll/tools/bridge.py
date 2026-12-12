#!/usr/bin/env python3
"""bridge.py: relays navigation snapshots between the synchro-scroll plug-in (in Lightroom Classic) and Chromaforge.

LrC's LrSocket only *listens* (a plug-in can't connect out), and Chromaforge's control port is JSON lines over TCP
that LrHttp can't speak, so this process connects to both.

  bridge.py run     --cf-port 19481 --token-file F --index Interop/lightroom-index.json
                    (--lrc-send-port 19491 --lrc-recv-port 19492 | --spool DIR)   [--direction both|to-cf|to-lrc]
  bridge.py oneshot --cf-port 19481 --token-file F --index ... '<snapshot json>'    one snapshot to Cf, then exit

Wire (JSON lines, one snapshot per line, photos are LrC uuids):
  {"t":"snap","origin":"lrc"|"cf","epoch":N,"seq":N,"module":"library","view":"grid","active":"<uuid>",
   "selected":["<uuid>",...],"source":{"kind":"...","key":"...","name":"..."}}

Transports to LrC:
  sockets: connects to the plug-in's `send` socket (we read LrC's snapshots) and `receive` socket (we write ours).
  spool:   appends to DIR/cf-to-lrc.jsonl, tails DIR/lrc-to-cf.jsonl (the plug-in does the opposite).

Every event is logged as a JSON line on stderr (and --log FILE) with a unix timestamp, so latency across the two apps
can be read off the two logs. Standard library only; run it with `python3 -I`.
"""
import argparse
import json
import os
import socket
import sys
import threading
import time

MODULES = {"library", "develop", "map", "book", "slideshow", "print", "web"}
CF_VIEW_TO_WIRE = {"detail": "loupe", "squareGrid": "grid", "photoGrid": "grid", "compare": "compare", "survey": "survey"}
WIRE_VIEW_TO_CF = {"loupe": "view.detail", "grid": "view.squareGrid", "compare": "view.compare", "survey": "view.survey"}
MAX_SELECTED = 5000
DEFAULT_SPOOL = os.path.expanduser("~/Library/Caches/synchro-scroll")


# ---------------------------------------------------------------------------------------------------- logging
class Log:
    def __init__(self, path=None):
        self.f = open(path, "a", buffering=1) if path else None
        self.lock = threading.Lock()

    def __call__(self, ev, **kw):
        line = json.dumps({"ts": round(time.time(), 4), "ev": ev, **kw}, separators=(",", ":"), default=str)
        with self.lock:
            print(line, file=sys.stderr, flush=True)
            if self.f:
                self.f.write(line + "\n")


# ---------------------------------------------------------------------------------------------------- snapshots
def set_key(xs):
    return "\n".join(sorted(str(x) for x in (xs or [])))


def source_key(s):
    return None if not isinstance(s, dict) else f"{s.get('kind')}|{s.get('key')}"


def equal(a, b):
    """Same rules as Snapshot.equal in the plug-in: a missing view or source on either side means 'can't tell'."""
    if a is None or b is None:
        return a is b
    if a.get("module") != b.get("module") or a.get("active") != b.get("active"):
        return False
    if set_key(a.get("selected")) != set_key(b.get("selected")):
        return False
    if a.get("view") and b.get("view") and a["view"] != b["view"]:
        return False
    sa, sb = source_key(a.get("source")), source_key(b.get("source"))
    return not (sa and sb and sa != sb)


def sanitize(raw):
    if not isinstance(raw, dict):
        return None
    s = {"selected": []}
    if raw.get("module") in MODULES:
        s["module"] = raw["module"]
    if raw.get("view") in WIRE_VIEW_TO_CF:
        s["view"] = raw["view"]
    if isinstance(raw.get("active"), str):
        s["active"] = raw["active"]
    if isinstance(raw.get("selected"), list):
        s["selected"] = [v for v in raw["selected"] if isinstance(v, str)][:MAX_SELECTED]
    src = raw.get("source")
    if isinstance(src, dict) and isinstance(src.get("kind"), str):
        s["source"] = {"kind": src["kind"], "key": str(src.get("key", "")), "name": str(src.get("name", ""))}
    return s


class Sync:
    """Echo and ordering logic; the same rules as Sync.lua in the plug-in."""

    def __init__(self, origin, quiet=0.5):
        self.origin, self.quiet = origin, quiet
        self.epoch = int(time.time())
        self.seq = 0
        self.last = None
        self.quiet_until = 0.0
        self.peers = {}
        self.lock = threading.Lock()

    def local_state(self, state):
        with self.lock:
            if self.last is not None and equal(state, self.last):
                return None
            if time.monotonic() < self.quiet_until:
                return None
            self.last = dict(state)
            self.seq += 1
            return {"t": "snap", "origin": self.origin, "epoch": self.epoch, "seq": self.seq, **state}

    def remote(self, snap):
        if not isinstance(snap, dict) or snap.get("origin") == self.origin or not isinstance(snap.get("origin"), str):
            return None
        seq = snap.get("seq")
        if not isinstance(seq, (int, float)):
            return None
        with self.lock:
            peer = self.peers.get(snap["origin"])
            if peer and peer[0] == snap.get("epoch") and seq <= peer[1]:
                return None
            self.peers[snap["origin"]] = (snap.get("epoch"), seq)
            state = sanitize(snap)
            if state is None or "module" not in state:
                return None
            if self.last is not None and equal(state, self.last):
                return None
            return state

    def applied(self, state):
        with self.lock:
            self.last = dict(state)
            self.quiet_until = time.monotonic() + self.quiet


# ---------------------------------------------------------------------------------------------------- Chromaforge
class Cf:
    """One JSON-lines control connection, authenticated; reconnects on an idle close or a lost connection."""

    def __init__(self, port, token, log):
        self.port, self.token, self.log = port, token, log
        self.sock = None
        self.buf = b""
        self.n = 0
        self.lock = threading.Lock()

    def _connect(self):
        self.close()
        s = socket.create_connection(("127.0.0.1", self.port), timeout=30)
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.sock, self.buf = s, b""
        r = self._call("auth", {"token": self.token})
        if not (r.get("ok") and r.get("result", {}).get("authenticated")):
            self.close()
            raise PermissionError(r.get("error", "auth refused"))

    def close(self):
        if self.sock:
            try:
                self.sock.close()
            except OSError:
                pass
        self.sock = None

    def _call(self, method, params):
        self.n += 1
        self.sock.sendall((json.dumps({"id": self.n, "method": method, "params": params}) + "\n").encode())
        while b"\n" not in self.buf:
            chunk = self.sock.recv(1 << 20)
            if not chunk:
                raise ConnectionError("closed")
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        return json.loads(line)

    def call(self, method, params=None, safe_to_retry=True):
        """A reply that is only the idle-close notice means the request never ran: reconnect and resend once."""
        with self.lock:
            for attempt in (0, 1):
                try:
                    if self.sock is None:
                        self._connect()
                    r = self._call(method, params or {})
                    if r.get("closed") == "idle":
                        self.log("cf-idle-close")
                        self.close()
                        continue
                    return r
                except (ConnectionError, OSError, ValueError) as e:
                    self.close()
                    self.log("cf-conn-error", error=str(e), attempt=attempt)
                    if not safe_to_retry:
                        raise
                    if attempt:
                        raise
        raise ConnectionError("no reply")

    def execute(self, command, params=None):
        return self.call("engine.execute", {"command": command, "params": params or {}})


def collection_key(key):
    """'<catalog path>:<local id>' with the catalog path's symlinks resolved, as LrC reports it."""
    if not isinstance(key, str) or ":" not in key:
        return key
    path, _, ident = key.rpartition(":")
    return os.path.realpath(path) + ":" + ident


class Mapping:
    """LrC uuid <-> Chromaforge photo id, from the library's Interop/lightroom-index.json."""

    def __init__(self, index_path):
        with open(index_path, encoding="utf-8") as f:
            idx = json.load(f)
        photos = idx.get("photos", {})
        self.to_cf = {u.upper(): i for u, i in photos.items()}
        self.to_lrc = {i: u for u, i in photos.items()}
        colls = idx.get("collections", {})
        # "<catalog path>:<local id>" (path canonical) <-> Cf album id
        self.album_of = {collection_key(k): i for k, i in colls.items()}
        self.coll_of = {i: collection_key(k) for k, i in colls.items()}

    def cf_ids(self, uuids):
        ids, missing = [], []
        for u in uuids:
            i = self.to_cf.get(str(u).upper())
            (ids.append(i) if i is not None else missing.append(u))
        return ids, missing

    def uuids(self, ids):
        out, missing = [], []
        for i in ids:
            u = self.to_lrc.get(i)
            (out.append(u) if u else missing.append(i))
        return out, missing


def folder_key(path):
    """A folder path in one canonical form: symlinks resolved (LrC reports real paths, Cf keeps the ones it
    imported, e.g. through /tmp or a symlinked folder), no trailing slash."""
    if not isinstance(path, str):
        return None
    return os.path.realpath(path).rstrip("/") or "/"


def cf_folder_path(cf, key):
    """The path Chromaforge lists (library.folders) for a wire folder key, or None."""
    r = cf.execute("library.folders")
    if not r.get("ok"):
        return None
    want = folder_key(key)
    stack = list(r["result"])
    while stack:
        n = stack.pop()
        if n.get("selectable") and folder_key(n.get("path")) == want:
            return n["path"]
        stack.extend(n.get("children", []))
    return None


def source_to_wire(st, mapping):
    """Cf's library.state source as a wire source, or None when LrC can't be told (a Cf-only album, memories...)."""
    src = st.get("source") or {}
    kind = src.get("kind")
    if kind == "all":
        return {"kind": "all", "key": "all", "name": st.get("sourceLabel", "")}
    if kind == "album" and src.get("id") in mapping.coll_of:
        return {"kind": "collection", "key": mapping.coll_of[src["id"]], "name": st.get("sourceLabel", "")}
    if kind == "libraryFolder" and st.get("libraryFolder"):
        return {"kind": "folder", "key": folder_key(st["libraryFolder"]), "name": st.get("sourceLabel", "")}
    return None


def source_to_cf(src, mapping, cf=None):
    """(command params for library.source, None) or (None, why not)."""
    kind = src.get("kind")
    if kind == "all":
        return {"kind": "all"}, None
    if kind == "collection":
        album = mapping.album_of.get(collection_key(src.get("key")))
        return ({"kind": "album", "id": album}, None) if album is not None else (None, "collection not in index")
    if kind == "folder":
        path = cf_folder_path(cf, src.get("key")) if cf else src.get("key")
        return ({"kind": "libraryFolder", "path": path}, None) if path else (None, "folder not in library")
    return None, f"unsupported kind {kind}"


def cf_state(cf, mapping):
    """Chromaforge's navigation state as a snapshot, or None if it can't be read."""
    ls = cf.execute("library.state")
    ui = cf.call("ui.inspect")
    if not (ls.get("ok") and ui.get("ok")):
        return None
    st, u = ls["result"], ui["result"].get("ui", {})
    sel = st.get("selection", {})
    uuids, missing = mapping.uuids(sel.get("ids", []))
    active = mapping.to_lrc.get(sel.get("active"))
    state = {"module": u.get("module") if u.get("module") in MODULES else None, "selected": uuids}
    if state["module"] is None:
        del state["module"]
    if active:
        state["active"] = active
    view = CF_VIEW_TO_WIRE.get(u.get("view"))
    if view and u.get("module") == "library":
        state["view"] = view
    state["_missing"] = len(missing)
    wire_src = source_to_wire(st, mapping)
    if wire_src:
        state["source"] = wire_src
    return state


def apply_to_cf(cf, mapping, state, log):
    """Apply a snapshot to Chromaforge: module, then selection, then view. Returns what it did."""
    done = {}
    if state.get("module"):
        r = cf.execute("module.switch", {"module": state["module"]})
        done["module"] = r.get("ok") or r.get("error")
    if state.get("source"):
        params, why = source_to_cf(state["source"], mapping, cf)
        cur = cf.execute("library.state")
        if params and cur.get("ok") and source_to_wire(cur["result"], mapping) and \
                source_key(source_to_wire(cur["result"], mapping)) == source_key(state["source"]):
            done["source"] = "same"
        elif params:
            r = cf.execute("library.source", params)
            done["source"] = r.get("ok") or r.get("error")
        else:
            done["source"] = why
    ids, missing = mapping.cf_ids(state.get("selected", []))
    if ids:
        act = mapping.to_cf.get(str(state.get("active", "")).upper(), ids[0])
        r = cf.execute("library.select", {"ids": ids, "active": act, "mode": "replace"})
        done["select"] = r.get("ok") or r.get("error")
    if missing:
        done["unmapped"] = len(missing)
    if state.get("view") in WIRE_VIEW_TO_CF and state.get("module", "library") == "library":
        r = cf.execute(WIRE_VIEW_TO_CF[state["view"]])
        done["view"] = r.get("ok") or r.get("error")
    return done


# ---------------------------------------------------------------------------------------------------- LrC links
class SocketLink:
    """We connect to the plug-in's two LrSocket listeners. `rx` reads its `send` socket, `tx` writes to its `receive` one."""

    def __init__(self, send_port, recv_port, on_line, log):
        self.send_port, self.recv_port, self.on_line, self.log = send_port, recv_port, on_line, log
        self.tx = None
        self.lock = threading.Lock()
        self.stop = False

    def start(self):
        threading.Thread(target=self._rx_loop, daemon=True).start()
        threading.Thread(target=self._tx_loop, daemon=True).start()

    def _rx_loop(self):
        while not self.stop:
            try:
                s = socket.create_connection(("127.0.0.1", self.send_port), timeout=3)
            except OSError:
                time.sleep(0.5)
                continue
            self.log("lrc-rx-connected", port=self.send_port)
            s.settimeout(None)
            buf = b""
            try:
                while not self.stop:
                    chunk = s.recv(65536)
                    if not chunk:
                        break
                    self.log("lrc-rx-chunk", bytes=len(chunk))
                    buf += chunk
                    while b"\n" in buf:
                        line, buf = buf.split(b"\n", 1)
                        if line.strip():
                            self.on_line(line.decode("utf-8", "replace"))
            except OSError as e:
                self.log("lrc-rx-error", error=str(e))
            finally:
                s.close()
            self.log("lrc-rx-closed")

    def _tx_loop(self):
        while not self.stop:
            if self.tx is None:
                try:
                    s = socket.create_connection(("127.0.0.1", self.recv_port), timeout=3)
                    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                    self.tx = s
                    self.log("lrc-tx-connected", port=self.recv_port)
                except OSError:
                    time.sleep(0.5)
                    continue
            time.sleep(0.25)

    def send(self, line):
        with self.lock:
            if self.tx is None:
                self.log("lrc-tx-drop", reason="not connected")
                return False
            try:
                self.tx.sendall((line + "\n").encode())
                return True
            except OSError as e:
                self.log("lrc-tx-error", error=str(e))
                try:
                    self.tx.close()
                finally:
                    self.tx = None
                return False


class SpoolLink:
    """Append-only JSON-lines files in DIR: we append to cf-to-lrc.jsonl and tail lrc-to-cf.jsonl."""

    def __init__(self, directory, on_line, log, interval=0.03):
        os.makedirs(directory, exist_ok=True)
        self.inp = os.path.join(directory, "lrc-to-cf.jsonl")
        self.out = os.path.join(directory, "cf-to-lrc.jsonl")
        self.on_line, self.log, self.interval = on_line, log, interval
        self.offset = os.path.getsize(self.inp) if os.path.exists(self.inp) else 0
        self.lock = threading.Lock()
        self.stop = False

    def start(self):
        threading.Thread(target=self._loop, daemon=True).start()

    def _loop(self):
        buf = b""
        while not self.stop:
            try:
                size = os.path.getsize(self.inp)
                if size < self.offset:
                    self.offset = 0  # truncated: start over
                if size > self.offset:
                    with open(self.inp, "rb") as f:
                        f.seek(self.offset)
                        data = f.read(size - self.offset)
                    self.offset += len(data)
                    buf += data
                    while b"\n" in buf:
                        line, buf = buf.split(b"\n", 1)
                        if line.strip():
                            self.on_line(line.decode("utf-8", "replace"))
            except FileNotFoundError:
                pass
            except OSError as e:
                self.log("spool-error", error=str(e))
            time.sleep(self.interval)

    def send(self, line):
        with self.lock, open(self.out, "a", encoding="utf-8") as f:
            f.write(line + "\n")
        return True


# ---------------------------------------------------------------------------------------------------- commands
def load_token(path):
    with open(path, encoding="utf-8") as f:
        return f.read().strip()


def cmd_oneshot(a, log):
    cf = Cf(a.cf_port, load_token(a.token_file), log)
    state = sanitize(json.loads(a.snapshot))
    if not state or "module" not in state:
        sys.exit("bridge: not a snapshot")
    t = time.time()
    done = apply_to_cf(cf, Mapping(a.index), state, log)
    log("oneshot-applied", done=done, ms=round((time.time() - t) * 1000, 1))


def cmd_run(a, log):
    cf = Cf(a.cf_port, load_token(a.token_file), log)
    mapping = Mapping(a.index)
    sync = Sync("cf", quiet=a.quiet)
    to_cf = a.direction in ("both", "to-cf")
    to_lrc = a.direction in ("both", "to-lrc")
    link = None

    def on_line(line):
        t0 = time.time()
        try:
            snap = json.loads(line)
        except ValueError:
            log("lrc-bad-line", line=line[:200])
            return
        log("lrc-snap", seq=snap.get("seq"), module=snap.get("module"), active=snap.get("active"),
            n=len(snap.get("selected") or []), sent_ts=snap.get("ts"))
        if not to_cf:
            return
        state = sync.remote(snap)
        if state is None:
            log("lrc-snap-ignored", seq=snap.get("seq"))
            return
        sync.applied(state)
        try:
            done = apply_to_cf(cf, mapping, state, log)
            # Record what Cf really ended up showing: if something didn't take (a source Cf lacks), that divergence
            # is ours to keep, not a user action to report back to the leader.
            actual = cf_state(cf, mapping)
            if actual is not None:
                actual.pop("_missing", None)
                sync.applied(actual)
                if not equal(actual, state):
                    log("apply-mismatch", wanted_module=state.get("module"), got_module=actual.get("module"),
                        wanted_source=state.get("source"), got_source=actual.get("source"),
                        same_selection=set_key(actual.get("selected")) == set_key(state.get("selected")))
        except (OSError, ConnectionError, ValueError) as e:
            log("cf-apply-error", error=str(e))
            return
        log("cf-applied", seq=snap.get("seq"), done=done, ms=round((time.time() - t0) * 1000, 1))

    if a.spool:
        link = SpoolLink(a.spool, on_line, log)
    else:
        link = SocketLink(a.lrc_send_port, a.lrc_recv_port, on_line, log)
    link.start()
    log("bridge-started", direction=a.direction, cf_port=a.cf_port, photos=len(mapping.to_cf),
        transport="spool" if a.spool else "sockets")

    last_poll_error = 0.0
    while True:
        time.sleep(a.poll)
        if not to_lrc:
            continue
        try:
            state = cf_state(cf, mapping)
        except (OSError, ConnectionError, ValueError) as e:
            if time.time() - last_poll_error > 5:
                log("cf-poll-error", error=str(e))
                last_poll_error = time.time()
            continue
        if state is None:
            continue
        missing = state.pop("_missing", 0)
        snap = sync.local_state(state)
        if snap is None:
            continue
        snap["ts"] = round(time.time(), 4)
        log("cf-state-changed", seq=snap["seq"], module=snap.get("module"), view=snap.get("view"),
            active=snap.get("active"), n=len(snap.get("selected", [])), unmapped=missing)
        link.send(json.dumps(snap, separators=(",", ":")))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    for name in ("run", "oneshot"):
        s = sub.add_parser(name)
        s.add_argument("--cf-port", type=int, default=19481)
        s.add_argument("--token-file", required=True)
        s.add_argument("--index", required=True, help="the Cf library's Interop/lightroom-index.json")
        s.add_argument("--log", help="also append the event log to this file")
        if name == "run":
            s.add_argument("--lrc-send-port", type=int, default=19491, help="the plug-in's send socket (we read it)")
            s.add_argument("--lrc-recv-port", type=int, default=19492, help="the plug-in's receive socket (we write it)")
            s.add_argument("--spool", nargs="?", const=DEFAULT_SPOOL,
                           help=f"use files in this directory instead of sockets (default {DEFAULT_SPOOL}, the plug-in's)")
            s.add_argument("--direction", choices=("both", "to-cf", "to-lrc"), default="both")
            s.add_argument("--poll", type=float, default=0.1, help="seconds between Cf state polls")
            s.add_argument("--quiet", type=float, default=0.5, help="hold local changes this long after applying")
        else:
            s.add_argument("snapshot", help="one snapshot as JSON")
    a = p.parse_args()
    log = Log(a.log)
    try:
        (cmd_run if a.cmd == "run" else cmd_oneshot)(a, log)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
