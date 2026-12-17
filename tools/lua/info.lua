-- Prints the keys of a plug-in's Info.lua that tools/lrp.py checks, one `key<TAB>value` per line.
-- Usage: lua info.lua <path/to/Info.lua>. Works under Lua 5.1 and later. LrC's globals are stubbed.
LOC = function(s) return (string.gsub(s, "^%$%$%$/[^=]*=", "")) end
WIN_ENV, MAC_ENV = false, true
_PLUGIN = { path = "", id = "" }

local ok, t = pcall(dofile, arg[1])
if not ok then
  io.stderr:write(tostring(t), "\n")
  os.exit(1)
end
if type(t) ~= "table" then
  io.stderr:write("Info.lua must return a table\n")
  os.exit(1)
end

local function out(k, v)
  if v ~= nil then io.write(k, "\t", tostring(v), "\n") end
end

out("LrToolkitIdentifier", t.LrToolkitIdentifier)
out("LrPluginName", t.LrPluginName)
out("LrSdkVersion", t.LrSdkVersion)
out("LrSdkMinimumVersion", t.LrSdkMinimumVersion)
if type(t.VERSION) == "table" then
  out("major", t.VERSION.major)
  out("minor", t.VERSION.minor)
  out("revision", t.VERSION.revision)
  out("build", t.VERSION.build)
  out("display", t.VERSION.display)
end
