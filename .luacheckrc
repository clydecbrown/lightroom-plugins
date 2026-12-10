-- Lightroom Classic runs Lua 5.1.
std = "lua51"
max_line_length = 120
-- LrC's globals. `import` loads an SDK namespace; `_PLUGIN` is the running plug-in; LOC localises a string.
read_globals = { "import", "_PLUGIN", "LOC", "WIN_ENV", "MAC_ENV" }

files["plugins/*/tests"] = { read_globals = { "import", "_PLUGIN", "LOC", "WIN_ENV", "MAC_ENV" }, max_line_length = false }
files["tools/lua/info.lua"] = { globals = { "_PLUGIN", "LOC", "WIN_ENV", "MAC_ENV" } }
files["tools/lua/lrtest.lua"] = { globals = { "import", "_PLUGIN", "LOC", "WIN_ENV", "MAC_ENV" } }
