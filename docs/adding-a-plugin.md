# Adding a plug-in

One folder per plug-in under `plugins/`, each released on its own (see [releasing.md](releasing.md)). The folder name is the
plug-in's short name: its tag prefix (`<name>-v<version>`), its issue label and the name of its release file
(`<name>-<version>.zip`). Lowercase letters, digits and `-`, not starting or ending with `-`.

The display name (`LrPluginName`, shown in the Plug-in Manager and menus) starts with a lowercase `ccb `, then what
the plug-in does: `ccb Rename by capture time`. It marks our plug-ins in the menus; keep it lowercase, never `CCB:`.

## Adding one

`plugins/<name>/` needs:

- `<name>.lrdevplugin/Info.lua`. `.lrdevplugin` marks it as a development plug-in; the release zip renames it to
  `.lrplugin`.

  ```lua
  return {
    LrSdkVersion = 15.3,          -- the newest SDK whose features it uses (the docs we develop with)
    LrSdkMinimumVersion = 15.0,   -- the oldest LrC it runs on (the newest API it calls); LrC won't load it below this
    LrToolkitIdentifier = "io.github.clydecbrown.lightroom.<name>",  -- never changes after the first release
    LrPluginName = LOC "$$$/<Name>/PluginName=ccb <What it does>",
    LrPluginInfoUrl = "https://github.com/clydecbrown/lightroom-plugins/tree/main/plugins/<name>",
    VERSION = { major = 0, minor = 1, revision = 0, display = "0.1.0" },   -- three numbers; the release tag must match it
    -- menu items, export/publish services, metadata providers, …
  }
  ```

  The rest of the plug-in's `.lua` files sit beside `Info.lua`. Keep logic in plain modules (`local M = {} … return
  M`) that tests can `require`, with SDK calls at the edges.

- `tests/<something>_test.lua`, run by `lrp.py check` under Lua 5.1 with `tools/lua/lrtest.lua` (see its header).

- `README.md`: what it does, a **`## What the plug-in changes`** section (what it reads, what it writes to the catalog, files,
  or other programs, and anything it deletes: LrC grants a plug-in everything, so the user decides from this), how to
  install it, and a link to its own releases,
  `https://github.com/clydecbrown/lightroom-plugins/releases?q=<name>-v&expanded=true`.

- `CHANGELOG.md` with an `## [Unreleased]` section that each change adds to, and a `## [x.y.z] - YYYY-MM-DD` section per
  release; the release notes are that section.

- An entry in `.github/ISSUE_TEMPLATE/*.yml` (the plug-in dropdown) and a label named `<name>`.

`python3 tools/lrp.py plugin <name>` checks the layout and builds the zip.
