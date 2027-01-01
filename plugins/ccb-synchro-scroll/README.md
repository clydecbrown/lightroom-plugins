# ccb Synchro Scroll

<img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/ccb-synchro-scroll.lrdevplugin/logo.png" alt="ccb Synchro Scroll logo" width="128" height="128">

Keeps [Lightroom Classic](https://www.adobe.com/products/photoshop-lightroom-classic.html) (LrC) and [Chromaforge](https://emmertex.github.io/chromaforge/) (Cf) and [LightCraft](https://github.com/storytold/lightcraft) (Lc) catalogs aligned on the same photos. Select a photo, switch module, or open a folder or collection in one app, and the other follows. Use it to compare the apps' user interfaces and before-and-after develop settings side by side.

Requires Lightroom Classic 6 or later; tested on recent versions. For macOS only.

<img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/images/lightroom_chromaforge_comparison.webp" alt="Lightroom Classic and Chromaforge side by side, following each other as photos are selected" width="640">

## Installing

Download the zip from the
[Releases page](https://github.com/clydecbrown/lightroom-plugins/releases?q=ccb-synchro-scroll&expanded=true), unzip it, move the `.lrplugin` file
somewhere permanent, and add it in LrC's **File ▸ Plug-in Manager ▸ Add**. To update, replace the file and click
**Reload Plug-in** (or restart LrC).

## Using it

- Quit LrC. Open Cf or Lc and import your photo catalog. Open LrC again.
- For LightCraft: Quit it, then open it from the Terminal app to enable external control. Type this:

  ```bash
  open -a LightCraft --args --control 7980
  ```

- In Chromaforge: open **Settings ▸ Connections ▸ External Control** and turn on the setting that lets other apps control it.

  <details>
   <summary>Screenshot</summary>
   <img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/images/chromaforge_settings.jpg" alt="Chromaforge Settings, Connections: External Control with Allow other apps to take control checked" width="340">
  </details>

- In Lightroom Classic: choose **Plug-in Extras ▸ Synch with Chromaforge or LightCraft…** and check **Synch**. The setting is remembered and resumes when LrC starts; closing the window leaves it running.

  <details>
   <summary>Screenshot</summary>
   <img src="https://raw.githubusercontent.com/clydecbrown/lightroom-plugins/main/plugins/ccb-synchro-scroll/images/lightroom_settings.jpg" alt="The Synch with Chromaforge window with Synch checked and a short log" width="360">
  </details>

- When you are done, uncheck **Synch**.

The plug-in window shows the messages sent and received between apps. It prints a warning when the other app can't be reached or when the catalogs don't match (the other app must have at least 90% of the LrC catalog's photos).

## What is kept in sync

The selection and active photo, the module, the source (all photographs, a folder or a collection) and the view (loupe or grid).

## Limits

- The `z` (zoom) toggle doesn't work.
- The `g` (grid view) and `e` (loupe view) toggles don't work from LrC. Use `⌘ ⌥ 1` and `⌘ ⌥ 2` to work around this, or drive LrC from the other app.
- Develop tools do not sync.
- Book, Print and Web modules do not sync.
- Folder and All Photographs changes sync while LrC is in Library; in Develop only collection changes do.
- macOS only.

## What the plug-in changes

- **Catalog:** Nothing is written to the photos. By changing selections and sources, it changes the state of each catalog.
- **Files:** a log at `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SynchroScroll.log`; a small scratch file in the system temp folder.
- **Other programs:** listens on localhost ports 19491 to 19494, and runs a small helper script (`relay.sh`, using `nc`) that connects them to Chromaforge's and LightCraft's control ports on 127.0.0.1 only. It stops the helper when you switch off the plug-in or quit LrC.

## More

- Releases: https://github.com/clydecbrown/lightroom-plugins/releases?q=ccb-synchro-scroll&expanded=true
- How it works, for developers: https://github.com/clydecbrown/lightroom-plugins/blob/main/docs/ccb-synchro-scroll.md
