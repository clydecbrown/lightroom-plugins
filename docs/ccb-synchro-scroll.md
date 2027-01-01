# ccb Synchro Scroll: how it works

Notes for people working on the plug-in. Its README (`plugins/ccb-synchro-scroll/README.md`) describes it for users.

## Connection

LrC's plug-in SDK can only *listen* on localhost, so for each app the plug-in binds two sockets (ports 19491 and 19492) and starts
`relay.sh`, three `nc` processes joined by two FIFOs, which connects them to Chromaforge's control port. The relay proves
itself with a random per-run token before the plug-in sends anything. It exits when any end closes, so switching off,
reloading the plug-in, quitting or force-quitting LrC leaves no process behind.

A listener from `LrSocket.bind` is finished once its connection closes, and `reconnect()` is only for timeouts, so when
the link goes down both sockets are closed and a fresh pair is bound for the next relay.

Chromaforge's control port and token are found from its `control-token-<port>` files in its settings folder
(`~/Library/Application Support/Chromaforge`, or the folder named by `CHROMAFORGE_CONFIG_DIR`), checked with a quick
request to skip the leftover file of a crashed run. For development, a file
`~/Library/Caches/synchro-scroll/follow.json` containing `{"cfgDir": "<folder>"}` points discovery at another settings
folder.

## Two apps at once

Each app has its own link (Chromaforge: ports 19491 and 19492; LightCraft: 19493 and 19494), relay, client and
`Follower`. LrC is in the middle: a change from one app is applied to LrC, and the other app's Follower sees LrC change
and passes it on. So as not to wait for LrC, `Hub.lua` also sends the change to the other app as soon as LrC has been
told; LrC's settled state corrects it if they differ. Only the applying Follower runs while LrC settles. Grid or loupe goes straight across,
since LrC can't report which it shows.

## Matching photos

Photos are matched through the `Interop/lightroom-index.json` that Chromaforge writes when it imports a Lightroom
catalog (`library.importLightroom`): LrC photo uuids to Chromaforge ids, and collections by catalog path and id. On each
connection the plug-in counts how many of the active catalog's photos the index knows; below 90% it doesn't sync.

## Source changes outside Library

Seen live: in Develop only collection changes can be applied (folders and All Photographs can't be chosen there, in
either app), so `SourceKey.applies_in` skips the others and the Follower doesn't count them as a failed apply.

## Testing

`python3 tools/lrp.py check` at the top of the repo runs the Lua tests. Two script tests are run by hand with
`python3 -I`, from `plugins/ccb-synchro-scroll/`: `tests/relay_test.py` (the relay against `tools/fake_cf.py` and
`tools/fake_lrc.py`, no apps needed) and `tests/latency_test.py`. `tools/latency.py` summarises the latency lines the
plug-in writes to its log.
