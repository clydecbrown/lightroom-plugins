# Changelog

## [Unreleased]

- Follow Chromaforge: selection, module, source (all photographs, folder, collection) and view (from Chromaforge) kept in
  step in both directions, with a direction setting (both, follow, lead).
- Self-managing: the plug-in finds Chromaforge's control port and token itself, starts and supervises its own relay
  (`relay.sh`), checks a per-run token before trusting it, and reconnects after Chromaforge restarts or LrC's sockets close.
  No helper to start by hand; nothing is left running when the plug-in stops, reloads or LrC quits or is force-quit.
- The photo mapping is loaded from the library's import index on every connection and again when Chromaforge opens
  another library.
- Menu: **Follow Chromaforge: switch on or off** and **Follow Chromaforge window…** (status, direction, log).
- Echo and ordering logic (`Sync`), with tests; a side that can't apply part of a snapshot keeps the difference instead of
  reporting it back.
- Latency lines in the log, summarised by `tools/latency.py`.
- Removed the probe window, the bridge helper (`tools/bridge.py`) and the spool/process transports.
