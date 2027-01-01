# ccb Synchro Scroll

<img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/ccb-synchro-scroll.lrdevplugin/logo.png" alt="ccb Synchro Scroll logo" width="128" height="128">

Keeps [Lightroom Classic](https://www.adobe.com/products/photoshop-lightroom-classic.html) (LrC)
and [Chromaforge](https://emmertex.github.io/chromaforge/) (Cf) catalogs aligned on the same photos. Select a photo,
switch module, or open a folder or collection in one app, and the other follows. Use it to compare the two apps' user
interfaces and before-and-after develop settings side by side.

Requires Lightroom Classic 6 or later; tested on recent versions. For macOS only.

<img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/images/lightroom_chromaforge_comparison.webp" alt="Lightroom Classic and Chromaforge side by side, following each other as photos are selected" width="640">

It also works with [LightCraft](https://github.com/storytold/lightcraft): see **LightCraft** below.

## Installing

Download the zip from the
[Releases page](https://github.com/clydecbrown/lightroom-plugins/releases?q=ccb-synchro-scroll&expanded=true), unzip it, move the `.lrplugin` file
somewhere permanent, and add it in LrC's **File ▸ Plug-in Manager ▸ Add**. To update, replace the file and click
**Reload Plug-in** (or restart LrC).

## Using it

- Quit Lightroom. Open Chromaforge and import your photo catalog. Open Lightroom again.
- In Chromaforge, open **Settings ▸ Connections ▸ External Control** and turn on the setting that lets other apps control it.

  <details>
   <summary>Screenshot</summary>
   <img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/images/chromaforge_settings.jpg" alt="Chromaforge Settings, Connections: External Control with Allow other apps to take control checked" width="340">
  </details>

- In LrC, choose **Plug-in Extras ▸ Synch with Chromaforge or LightCraft…** and check **Synch**. The setting is remembered and resumes when LrC starts; closing the window leaves it running.

  <details>
   <summary>Screenshot</summary>
   <img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/images/lightroom_settings.jpg" alt="The Synch with Chromaforge window with Synch checked and a short log" width="360">
  </details>

- When you are done, uncheck **Synch**.

The window shows the last ten things sent and received, and tells you when Chromaforge can't be reached or when the
catalogs don't match (Chromaforge's library must know at least 90% of the Lightroom catalog's photos). If Chromaforge quits,
restarts or opens another library, the plug-in reconnects on its own.

## LightCraft

Import your Lightroom catalog into LightCraft, then quit it and start it with its control port open:

```bash
open -a LightCraft --args --control 7980
```

Check **Synch** in LrC as above. Chromaforge and LightCraft can run at the same time: LrC sits in the middle, so a
change in any of the three reaches the other two. With **Lightroom follows**, both apps drive LrC but not each other.

**While LightCraft runs like this, its control port asks for no sign-in: any program on your Mac can control it,
including changing your library.** Quit LightCraft when you are done.

LightCraft has no modules, so its views and panels stand in for them:

| LightCraft | LrC |
|---|---|
| Grid, or a photo with no editing panel | Library |
| A photo with an editing panel (Edit, Crop, Remove, Masking…) | Develop |
| Map view | Map |

From LrC, Develop shows the photo with an editing panel, Library closes that panel, and Map shows the map. LrC doesn't
tell plug-ins whether it shows a grid or a loupe, so that follows from LightCraft only.

## What is kept in sync

The selection and active photo, the module, the source (all photographs, a folder or a collection) and the view
(loupe or grid, from Chromaforge to LrC only).

## Limits

- The `z` (zoom) toggle doesn't work.
- The `g` (grid view) and `e` (loupe view) toggles don't carry from LrC, which doesn't tell plug-ins which view it
  shows. They do carry from Chromaforge and LightCraft. In LrC, `⌘ ⌥ 1` and `⌘ ⌥ 2` switch modules and do sync.
- Develop tools do not sync.
- Book, Print and Web modules do not sync.
- Folder and All Photographs changes sync while LrC is in Library; in Develop only collection changes do.
- macOS only.

## What the plug-in changes

- **Catalog:** Nothing is written to the photos. By changing selections and sources, it changes the state of each catalog.
- **Files:** a log at `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SynchroScroll.log`; a small scratch file in the system temp folder.
- **Other programs:** listens on localhost ports 19491 to 19494, and runs a small helper script (`relay.sh`, using `nc`) that connects them to Chromaforge's and LightCraft's control ports on 127.0.0.1 only. It stops the helper when you switch off or quit LrC. While Cf's External Control setting is on, any program of yours that can read Cf's settings folder can control Cf.

## More

- Releases: https://github.com/clydecbrown/lightroom-plugins/releases?q=ccb-synchro-scroll&expanded=true
- How it works, for developers: https://github.com/clydecbrown/lightroom-plugins/blob/main/docs/ccb-synchro-scroll.md
