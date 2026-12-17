# Lightroom Classic plug-ins

Plug-ins for Adobe Lightroom Classic, made by [clydecbrown](https://github.com/clydecbrown). Each one is released on
its own, and each one says in its README exactly what it reads and changes.

## Plug-ins

| Plug-in | What it does |
| --- | --- |
| [ccb Synchro Scroll](plugins/ccb-synchro-scroll) | Keeps Lightroom Classic and Chromaforge on the same photos: select a photo, change module, or open a folder or collection in one app and the other follows. |

## Installing

Needs Lightroom Classic 15 or later. Download a plug-in's zip from the
[Releases page](https://github.com/clydecbrown/lightroom-plugins/releases), unzip it, move the `.lrplugin` folder
somewhere permanent, and add it in LrC's **File ▸ Plug-in Manager ▸ Add**. To update, replace the folder and click
**Reload Plug-in** (or restart LrC). A plug-in's README has its own setup steps.

## Reporting problems

Open an [issue](https://github.com/clydecbrown/lightroom-plugins/issues/new/choose) and say which plug-in it is about.

## For developers

How the repository is laid out, built, checked and released is in [docs/](docs/); the rules for code (and for
coding agents) are in [AGENTS.md](AGENTS.md).

## Licence

GPL-3.0-or-later ([LICENSE](LICENSE)). A plug-in that needs another licence carries its own `LICENSE` in its folder and
says so in its README. Adobe's SDK and sample code aren't part of this repository.
