#!/bin/bash
# relay.sh SEND_PORT RECV_PORT CF_PORT: joins LrC's two LrSocket listeners to Chromaforge's control port, using only nc.
# SEND_PORT is LrC's "send" socket (we read what the plug-in writes), RECV_PORT its "receive" socket (we write replies).
# It exits as soon as ANY of the three connections ends, so closing LrC's sockets, LrC dying, or Chromaforge going away
# all stop it, and nothing is left behind. Works with macOS's bash 3.2.
set -u
D=$(mktemp -d "${TMPDIR:-/tmp}/synchro-relay.XXXXXX") || exit 1
mkfifo "$D/up" "$D/down" || exit 1
PIDS=""
cleanup() {
  # shellcheck disable=SC2086
  [ -n "$PIDS" ] && kill $PIDS 2>/dev/null
  rm -f "$D/up" "$D/down"; rmdir "$D" 2>/dev/null
}
trap cleanup EXIT
trap 'exit 0' TERM INT HUP
nc 127.0.0.1 "$1" >"$D/up" 2>/dev/null & PIDS="$!"
nc 127.0.0.1 "$3" <"$D/up" >"$D/down" 2>/dev/null & PIDS="$PIDS $!"
nc 127.0.0.1 "$2" <"$D/down" >/dev/null 2>&1 & PIDS="$PIDS $!"
while :; do
  for p in $PIDS; do kill -0 "$p" 2>/dev/null || exit 0; done
  sleep 0.2
done
