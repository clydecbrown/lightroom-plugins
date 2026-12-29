# Changelog

## [Unreleased]

- Synch with Chromaforge: selection, module, source (all photographs, folder, collection) and view (from Chromaforge) kept in
  step in both directions, with a direction setting (both, follow, lead).
- Self-managing: the plug-in finds Chromaforge's control port and token itself, starts and supervises its own relay
  (`relay.sh`), checks a per-run token before trusting it, and reconnects after Chromaforge restarts or LrC's sockets close.
  No helper to start by hand; nothing is left running when the plug-in stops, reloads or LrC quits or is force-quit.
- The photo mapping is loaded from the library's import index on every connection and again when Chromaforge opens
  another library.
- Menu: **Synch with Chromaforge…** (setup steps, a **Synch** checkbox, direction, a short log of what was sent and
  received). The window remembers its position.
- Catalog check: on each connection the plug-in counts how many of the catalog's photos Chromaforge's import index
  knows. Below 90% it doesn't sync and says so on every retry.
- Runs on Lightroom Classic 6 or later (the SDK's minimum for the calls it uses). Only tested on current versions.
- Plug-in Manager panel: the logo, what it does, whether Synch is on and where to configure it, the licence and a documentation button.
  The release zip now carries `LICENSE` and `README.md`.
- Echo and ordering logic (`Sync`), with tests; a side that can't apply part of a snapshot keeps the difference instead of
  reporting it back.
- Latency lines in the log, summarised by `tools/latency.py`.
- Removed the probe window, the bridge helper (`tools/bridge.py`) and the spool/process transports.
