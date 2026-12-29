# ccb Synchro Scroll

<img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/ccb-synchro-scroll.lrdevplugin/logo.png" alt="ccb Synchro Scroll logo" width="128" height="128">

Keeps [Lightroom Classic](https://www.adobe.com/products/photoshop-lightroom-classic.html) (LrC)
and [Chromaforge](https://emmertex.github.io/chromaforge/) catalogs aligned on the same photos. Select a photo,
switch module, or open a folder or collection in one app, and the other follows. Use it to compare the two apps' user
interfaces and before-and-after develop settings side by side.

Chromaforge needs a copy of your catalog, imported from the same Lightroom catalog. macOS only. Needs Lightroom Classic 6 or later; tested on current versions.

## Using it

1. Quit Lightroom. Open Chromaforge and import the photo catalog. Open Lightroom again.
2. In Chromaforge, open **Settings ▸ Connections ▸ External Control** and turn on the setting that lets other apps control it.
3. In LrC, add `ccb-synchro-scroll.lrdevplugin` in the Plug-in Manager (File ▸ Plug-in Manager ▸ Add), then choose **Plug-in Extras ▸ Synch with Chromaforge…** and check **Synch**. The setting is remembered and resumes when LrC starts; closing the window leaves it running.
4. When you are done, uncheck **Synch**.

**Direction** is *Both directions* (default), *Chromaforge leads Lightroom* or *Lightroom leads Chromaforge*.

The window shows the last ten things sent and received, and tells you when Chromaforge can't be reached or when the
catalogs don't match (Chromaforge's library must know at least 90% of this catalog's photos). If Chromaforge quits,
restarts or opens another library, the plug-in reconnects on its own.

## What is kept in step

The selection and active photo, the module, the source (all photographs, a folder or a collection) and the view
(loupe or grid, from Chromaforge to LrC only). A change shows up in the other app after about 0.1 s (LrC to
Chromaforge) or 0.3 s (Chromaforge to LrC).

## Known limits

- The Library, Develop, Map and Slideshow modules follow; Book, Print and Web don't yet.
- Folder and All Photographs changes follow while LrC is in Library; in Develop only collection changes follow.
- macOS only.

## What it changes

- **Catalog:** nothing is written. It reads the selection, the active sources, the library filter and each photo's
  `uuid`. When Chromaforge leads, it changes LrC's *selection*, module, source and view, which is navigation, not
  catalog data.
- **Files:** a log under `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/` (`SynchroScroll.log`); a small scratch file in
  the system temp folder; plug-in preferences (on or off, and the direction).
- **Other programs:** listens on localhost ports 19491 and 19492, and runs a small helper script (`relay.sh`, using
  `nc`) that connects them to Chromaforge's control port on 127.0.0.1 only. It stops the helper when you switch off or
  quit LrC. While Chromaforge's External Control setting is on, any program of yours that can read Chromaforge's settings
  folder can control Chromaforge; that is Chromaforge's setting, not this plug-in's.
- **Deletes nothing.**

## More

- Releases: https://github.com/clydecbrown/lightroom-plugins/releases?q=ccb-synchro-scroll-v&expanded=true
- How it works, for developers: https://github.com/clydecbrown/lightroom-plugins/blob/main/docs/ccb-synchro-scroll.md
