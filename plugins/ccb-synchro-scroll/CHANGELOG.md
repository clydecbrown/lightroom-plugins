# Changelog

## [Unreleased]

## [0.2.0] - 2026-12-31

- LightCraft support: the plug-in connects to LightCraft started with `--control 7980`. LightCraft's views and panels
  stand in for LrC's Library, Develop and Map modules.
- Chromaforge and LightCraft can run at the same time: LrC sits in the middle and all three follow each other.
- The menu item is now **Synch with Chromaforge or LightCraft…**, and the window's log names the app on each line.
- The plug-in now uses localhost ports 19491 to 19494.
- Switching between grid and loupe in Chromaforge now reaches LrC.

## [0.1.0] - 2026-12-28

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
