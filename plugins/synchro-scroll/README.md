# ccb: Synchro Scroll (probe)

Work in progress (probe; the helper is expected to be replaced by Chromaforge connecting to LrC's sockets itself): a probe for keeping Lightroom Classic's navigation (selection, module, source) in step with
Chromaforge, in either or both directions. Not released.

**Plug-in menu:** File ▸ Plug-in Extras ▸ Synchro Scroll probe… (or Library ▸ Plug-in Extras) opens a floating
window that stays open while you work. It logs every navigation change it can see, with a timestamp.

## What LrC lets a plug-in see

- Selection and the active source (folder/collection) change: pushed, by the floating window's observers.
- Module and the library filter: polled every 0.1 s (no observer exists).
- Loupe vs grid (`e` / `g`): not visible at all, so the probe can't send it. It can set it (`showView`) when
  Chromaforge sends it.

## Modes and transports

Modes: observe only; LrC → Chromaforge; LrC ← Chromaforge; both. Snapshots, not keystrokes, go over the wire
(`{module, view, active, selected, source}` with photos as LrC uuids, plus `origin`, `epoch`, `seq`), so a side
applies the absolute state and ignores echoes.

Transports (`Transport.lua`): LrSocket pair + helper (`tools/bridge.py`), spool files + helper, or one helper process
per event (send only). LrSocket only listens, and Chromaforge's control port isn't HTTP, hence the helper.

## Running it

1. A Chromaforge library imported from the same (scratch) catalog: its `Interop/lightroom-index.json` maps LrC photo
   uuids to Chromaforge ids. Start Chromaforge with `--control 19481 --control-token <64 hex>`.
2. `python3 -I tools/bridge.py run --token-file <file holding the token> --index <library>/Interop/lightroom-index.json`
   (`--spool DIR` for the file transport). `tools/fake_lrc.py` stands in for LrC to test the bridge alone.
3. Add `synchro-scroll.lrdevplugin` in the Plug-in Manager, open the probe window, pick mode and transport, and fill in
   the token file and index paths.

Log: `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SynchroScroll.log`; the bridge logs JSON lines on stderr.

## What it changes

- **Catalog:** nothing is written. It reads the selection, the active sources, the library filter and each selected
  photo's `uuid`. In the receiving modes it changes the *selection*, the module and the view (`setSelectedPhotos`,
  `switchToModule`, `showView`), which is navigation, not catalog data.
- **Files:** a log under `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/`; with the file transport, two `.jsonl` files
  in the spool folder (default `~/Library/Caches/synchro-scroll`). Plug-in preferences hold the mode and paths.
- **Other programs:** listens on localhost ports 19491 and 19492 (socket transport); with the process-per-event
  transport it runs `/usr/bin/python3 tools/bridge.py oneshot …` for each change. The helper talks to Chromaforge's
  control port on 127.0.0.1.
- **Deletes nothing.**

Releases: https://github.com/clydecbrown/lightroom-plugins/releases?q=synchro-scroll-v&expanded=true
