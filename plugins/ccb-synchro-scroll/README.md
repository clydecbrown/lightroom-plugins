# ccb Synchro Scroll

Keeps Lightroom Classic (LrC) and Chromaforge on the same photos. Select a photo, switch module, or open a folder or
collection in one app and the other follows. Chromaforge needs a copy of your catalog imported from the same Lightroom
catalog (`library.importLightroom`). macOS only. Not released yet.

## Using it

1. Quit Lightroom. Open Chromaforge and import this catalog. Open Lightroom again.
2. In Chromaforge, open **Settings ▸ Connections ▸ External Control** and turn on the setting that lets other apps
   control it. The plug-in finds the port and its token by itself; you type nothing.
3. In LrC, add `ccb-synchro-scroll.lrdevplugin` in the Plug-in Manager, then choose **Plug-in Extras ▸ Synch with
   Chromaforge…** and check **Synch**. The setting is remembered and resumes when LrC starts; closing the window leaves
   it running.
4. When you are done, uncheck **Synch**.

The window lists what was sent and received, oldest first, newest at the bottom (the last 10, coloured by kind), and says so when Chromaforge can't be reached
or the catalogs don't match: Chromaforge's library must know at
least 90% of this catalog's photos (the check is made on each connection, and the message repeats until it passes); it is empty while Synch is off. If Chromaforge quits, restarts or
opens another library, the plug-in reconnects and reloads its photo mapping on its own.
**Direction** is *Both directions* (default), *Chromaforge leads Lightroom* (LrC only receives) or *Lightroom leads
Chromaforge* (LrC only sends).

What is kept in step: selection and the active photo, the module, the source (all photographs, a folder, a collection),
and the view (loupe or grid, Chromaforge to LrC only: LrC doesn't expose its own). Typical delay is about 0.1 s from LrC
to Chromaforge and about 0.3 s the other way (Chromaforge is polled).

## Known limits

- Module follows for Library, Develop, Map and Slideshow; the other modules (Book, Print, Web) don't follow yet.
- Folder and All Photographs changes follow while LrC is in the Library module; in Develop only collection changes follow.
- macOS only.

## How it works

LrC's plug-in SDK can only *listen* on localhost, so the plug-in binds two sockets (ports 19491 and 19492) and starts
`relay.sh`, three `nc` processes joined by two FIFOs, which connects them to Chromaforge's control port. The relay proves
itself with a random per-run token before the plug-in sends anything. It exits when any end closes, so switching off,
reloading the plug-in, quitting or force-quitting LrC leaves no process behind.

Chromaforge's control port and token are found from its `control-token-<port>` files in its settings folder
(`~/Library/Application Support/Chromaforge`, or the folder named by `CHROMAFORGE_CONFIG_DIR`), checked with a quick
request to skip the leftover file of a crashed run. For development, a file
`~/Library/Caches/synchro-scroll/follow.json` containing `{"cfgDir": "<folder>"}` points discovery at another settings folder.

Photos are matched through the `Interop/lightroom-index.json` that Chromaforge writes when it imports a Lightroom
catalog: LrC photo uuids to Chromaforge ids, and collections by catalog path and id.

## What it changes

- **Catalog:** nothing is written. It reads the selection, the active sources, the library filter and each selected
  photo's `uuid`. When Chromaforge leads it changes LrC's *selection*, module, source and view
  (`setSelectedPhotos`, `switchToModule`, `setActiveSources`, `showView`), which is navigation, not catalog data.
- **Files:** a log under `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/` (`SynchroScroll.log`); a small scratch file in
  the system temp folder for resolving real paths; plug-in preferences hold on/off and the direction.
- **Other programs:** listens on localhost ports 19491 and 19492; runs `/bin/bash relay.sh` and `nc`, and a short `/bin/sh`
  script that resolves symlinks in folder paths (`cd -P`; the SDK has no realpath). The relay talks to Chromaforge's control port on 127.0.0.1 only. Any program of yours that can read
  Chromaforge's settings folder can drive Chromaforge while its control port is on; that is Chromaforge's setting, not
  this plug-in's.
- **Deletes nothing.**

## Developing

`python3 tools/lrp.py check` at the top of the repo runs the Lua tests. Two script tests are run by hand with
`python3 -I`: `tests/relay_test.py` (the relay against `tools/fake_cf.py` and `tools/fake_lrc.py`, no apps needed) and
`tests/latency_test.py`. `tools/latency.py` summarises the latency lines the plug-in writes to its log.

Releases: https://github.com/clydecbrown/lightroom-plugins/releases?q=ccb-synchro-scroll-v&expanded=true
