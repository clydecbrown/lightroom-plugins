# Instructions for agents

This repository holds plug-ins for Adobe Lightroom Classic (LrC), written in Lua against the Lightroom Classic SDK.
A plug-in runs inside the app people trust with their photos and catalogs. `docs/` explains the layout, builds, versions
and releases (`docs/development.md`, `docs/releasing.md`) and how to add a plug-in (`docs/adding-a-plugin.md`).

## Start here

- **The host's contract is Adobe's Lightroom Classic SDK** (API reference and programmer's guide) for the
  `LrSdkVersion` a plug-in declares: 15.3, with a `LrSdkMinimumVersion` that is the newest "First supported in" of any
  call it makes (15.0 unless the plug-in needs less). The API reference gives each call's
  "First supported in version", and one newer than the plug-in's minimum needs a check of `LrApplication.versionTable()` before
  use, with a fallback or a message. In SDK 15.3 that's `catalog:getPhotosAvailableForEditing`,
  `catalog:pasteSettings`, `photo:isAvailableForEditing`, `photo:needsUpdateAISettings` and
  `LrDevelopController.setEnhance`.
- LrC runs **Lua 5.1**: no `goto`, `//`, bitwise operators, `<const>`, `table.unpack` (use `unpack`) or `utf8`.
  luacheck catches the library calls and CI's Lua 5.1 `luac` the syntax.
- **Quality gate before every commit: `python3 tools/lrp.py check`** (layout, Lua 5.1 syntax, luacheck, each
  plug-in's tests) and `python3 tools/test_lrp.py` when `tools/` changed. Commit only green states, one topic per
  commit, and never mix two plug-ins in one commit.

## Names

- A plug-in's folder name (`plugins/<name>/`) is its tag prefix, its issue label and the name of its release file.
- The display name (`LrPluginName`) starts with a lowercase `ccb ` (no colon).
- `LrToolkitIdentifier` is `io.github.clydecbrown.lightroom.<name>` and never changes after the first release: LrC
  keys a plug-in's preferences and its catalog metadata by it, so a new identifier is a different plug-in.

## Never break the user's catalog (outranks feature work)

- **Catalog writes go through `catalog:withWriteAccessDo` (or `withPrivateWriteAccessDo` for plug-in metadata),
  with an undo name the user can read.** Keep each write small and re-runnable: a second run must not add or change
  anything twice.
- **Errors reach the user as a message, not a stack trace.** Run work in `LrTasks.startAsyncTask` /
  `LrFunctionContext.callWithContext` with a cleanup or failure handler, and use `LrTasks.pcall` (not plain `pcall`,
  which can't yield across a catalog or network call). Tell the user what failed and what to do.
- **Treat input as hostile:** metadata, file contents, another program's output, preferences from an older version.
  Check types and `nil`s; don't assume a field is set.
- **Long work shows progress** (`LrProgressScope`) and checks `isCanceled()`.
- **Never delete or move the user's photos or catalogs.** A plug-in that must remove something asks first, in its own
  dialog, and says what will go.

## Clean-room and licences

- **A plug-in for a third-party program talks to it only through what was observed of its documented or visible
  behaviour** (command-line arguments, files it reads and writes). Never read, disassemble or copy anything inside a
  vendor's app bundle or its plug-ins (including other plug-ins installed in LrC).
- **Never copy Adobe's SDK sample plug-ins** into this repo: they aren't GPL. Read the SDK docs, write our own code.
- **Never use Adobe assets** (icons, images, fonts, presets, profiles, LUTs, sample photos).
- **Never send OS-level synthetic input** (osascript keystrokes or clicks, `cliclick`, accessibility automation).
- **The repository is GPL-3.0-or-later** (`LICENSE`). Code must be under a compatible licence (MIT, BSD-2/3-Clause,
  Apache-2.0, ISC, Zlib, CC0, LGPL, MPL-2.0, GPL-3.0, GPL-2.0-or-later). AGPL, SSPL, GPL-2.0-only, "non-commercial"
  terms and code with no licence stay out. No licence headers in source files.

## Testing

- **Unit tests run under plain Lua 5.1**, outside LrC: `plugins/<name>/tests/*_test.lua`, with `tools/lua/lrtest.lua`
  as the harness. Keep logic in plain modules that a test can `require`, and stub only the SDK namespaces a test
  needs (`lrtest.stub`). An `import` with no stub fails loudly.
- **New features need at least one test that would fail without them.** Watch it fail first, for the right reason.
- **Never test against a real catalog or real photos.** Live tests use a scratch catalog and a plug-in added by path
  in the Plug-in Manager (the `.lrdevplugin` folder).
- **Never commit media**: no photos, raw files, video or catalogs. Fixtures are small, generated text.
