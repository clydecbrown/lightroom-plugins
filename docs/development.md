# Developing

How this repository is laid out, built and checked. Releasing is in [releasing.md](releasing.md); adding a plug-in
is in [adding-a-plugin.md](adding-a-plugin.md); the rules for code and agents are in [AGENTS.md](../AGENTS.md).

## Layout

- `plugins/<name>/`: one plug-in. `<name>.lrdevplugin/` is the plug-in itself (add this folder in LrC's Plug-in
  Manager to run it from source); `README.md`, `CHANGELOG.md` and `tests/` sit beside it and don't ship.
  [adding-a-plugin.md](adding-a-plugin.md) explains how to add one.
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

## CI

On every pull request and push to `main`: the tool's tests, the full check of the fixture plug-in (so Lua 5.1 and
luacheck are exercised even with no plug-ins), the check of every plug-in, then a matrix over `plugins/*` that builds
each zip and keeps it as an artifact for a week.

## Issues

Each plug-in has a label named like its folder, and the issue templates ask which plug-in an issue is about.
