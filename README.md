# Lightroom Classic plug-ins

Lua plug-ins for Adobe Lightroom Classic. Each plug-in is released on its own.

## Layout

- `plugins/<name>/`: one plug-in. `<name>.lrdevplugin/` is the plug-in itself (add this folder in LrC's Plug-in
  Manager to run it from source); `README.md`, `CHANGELOG.md` and `tests/` sit beside it and don't ship.
  `plugins/README.md` explains how to add one.
- `tools/lrp.py`: checks, builds and releases (`python3 tools/lrp.py --help`). Standard-library Python 3.
- `tools/lua/`: `lrtest.lua`, the test harness for plug-in code outside LrC, and `info.lua`, which reads `Info.lua`.
- `tools/testdata/`: a fixture plug-in for `tools/test_lrp.py`. Not a real plug-in.

## Building

```sh
python3 tools/lrp.py check                 # every plug-in: layout, Lua 5.1 syntax, luacheck, tests
python3 tools/lrp.py plugin <name>         # → dist/<name>-<version>.zip, holding <name>.lrplugin/
python3 tools/test_lrp.py                  # the tool's own tests
```

LrC runs Lua 5.1. Locally, any Lua (Homebrew's 5.x) and luacheck (`brew install luacheck`, `std = "lua51"` in
`.luacheckrc`) are enough: luacheck flags 5.2+ library calls (`table.unpack`, `utf8`, `string.pack`, …), and the tests
run under the local Lua. Neither catches 5.2+ *syntax* (`goto`, `//`, bitwise operators, `<const>`), so `check` uses a
Lua 5.1 `luac` when there is one (`luac5.1` on `PATH`, or `LUAC51=<path>`) and says so when there isn't. CI installs
Lua 5.1 and luacheck, runs the syntax check and the tests under 5.1, and treats a missing tool as an error.

## Versions

Each plug-in has its own version: `VERSION = { major = …, minor = …, revision = …, display = "x.y.z" }` in its `Info.lua`,
which is what the Plug-in Manager shows. It's the only place the version is written; `lrp.py` reads it from there.

## Releases

A tag `<name>-v<major>.<minor>.<revision>` releases that plug-in alone:

1. On a branch, set the new `VERSION` in `plugins/<name>/<name>.lrdevplugin/Info.lua` and turn the changelog's
   `[Unreleased]` items into a `## [<version>] - <date>` section of `CHANGELOG.md`. Before dating it, check the
   section lists every user-visible change since the last tag
   (`git log --no-merges <name>-v<last>..origin/main -- plugins/<name> tools/lua`) and sort it, most significant
   first: new features; what an updater must do or will notice at once; fixes; everything else. Merge to `main`.
2. Tag the merge on `main` and push the tag: `git tag <name>-v0.1.0 origin/main && git push origin <name>-v0.1.0`.
3. The release workflow (`.github/workflows/release.yml`) checks the tag is on `main`, runs the same checks as CI,
   and runs `lrp.py release <tag>`, which checks that the plug-in exists and that its `VERSION` and changelog section
   match the tag. It publishes a release titled "<display name> plug-in <version>" holding `<name>-<version>.zip`
   (the plug-in as `<name>.lrplugin/`, with its `LICENSE` and `README.md`), its `.sha256`, and the changelog section as notes. Other plug-ins aren't
   touched.

`python3 tools/lrp.py release <tag>` builds the same files into `dist/` locally, without publishing.

Zips are reproducible on any machine: entries sorted and stored (not compressed), fixed times and modes, no dotfiles. **Verify a release** (Actions ▸ Verify a
release ▸ Run workflow, with a tag) rebuilds the tag and compares it with the published zip byte for byte.

GitHub's "latest release" is per repository, so it points at whichever plug-in shipped last. Each plug-in's README
links to its own releases instead
(`https://github.com/clydecbrown/lightroom-plugins/releases?q=<name>-v&expanded=true`).

### Installing a release

Download `<name>-<version>.zip`, unzip it, move `<name>.lrplugin` somewhere permanent, and add it in LrC's
**File ▸ Plug-in Manager ▸ Add**. To update, replace the folder and click **Reload Plug-in** (or restart LrC).

## CI

On every pull request and push to `main`: the tool's tests, the full check of the fixture plug-in (so Lua 5.1 and
luacheck are exercised even with no plug-ins), the check of every plug-in, then a matrix over `plugins/*` that builds
each zip and keeps it as an artifact for a week.

## Issues

Each plug-in has a label named like its folder, and the issue templates ask which plug-in an issue is about.

## Licence

GPL-3.0-or-later (`LICENSE`). A plug-in that needs another licence carries its own `LICENSE` in its folder and says
so in its README. Adobe's SDK and sample code aren't part of this repository.
