-- A small test harness for plug-in code outside Lightroom. Tests run under plain Lua 5.1 (`lrp.py check`), with
-- LUA_PATH set to the plug-in's .lrdevplugin folder and this folder, so `require "Module"` finds plug-in modules.
--
--   local t = require "lrtest"
--   t.stub("LrStringUtils", { trimWhitespace = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end })
--   local M = require "MyModule"            -- its import "LrStringUtils" gets the stub
--   t.test("trims", function() t.eq(M.clean("  a "), "a") end)
--   t.done()                                -- exits 1 if anything failed
--
-- An `import` of an SDK namespace without a stub raises an error naming it: keep logic in plain functions, and stub
-- only what a test needs.

local M = { stubs = {}, passed = 0, failed = 0 }

function M.stub(name, value)
  M.stubs[name] = value
end

-- LrC's globals.
function import(name) -- luacheck: ignore 111
  local s = M.stubs[name]
  if s == nil then
    error("no stub for import \"" .. tostring(name) .. "\" (lrtest.stub it)", 2)
  end
  return s
end
LOC = function(s) return (string.gsub(s, "^%$%$%$/[^=]*=", "")) end -- luacheck: ignore 111
WIN_ENV, MAC_ENV = false, true -- luacheck: ignore 111
_PLUGIN = _PLUGIN or { path = ".", id = "test" } -- luacheck: ignore 111

local function show(v)
  if type(v) == "string" then return string.format("%q", v) end
  return tostring(v)
end

function M.eq(got, want, msg)
  if got ~= want then
    error((msg and (msg .. ": ") or "") .. "got " .. show(got) .. ", want " .. show(want), 2)
  end
end

function M.ok(cond, msg)
  if not cond then error(msg or "expected a true value", 2) end
end

function M.fails(fn, pattern)
  local ok, err = pcall(fn)
  if ok then error("expected an error", 2) end
  if pattern and not string.find(tostring(err), pattern) then
    error("error " .. show(tostring(err)) .. " doesn't match " .. show(pattern), 2)
  end
end

function M.test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    M.passed = M.passed + 1
    io.write("ok   ", name, "\n")
  else
    M.failed = M.failed + 1
    io.write("FAIL ", name, ": ", tostring(err), "\n")
  end
end

function M.done()
  io.write(M.passed, " passed, ", M.failed, " failed\n")
  if M.failed > 0 then os.exit(1) end
end

return M
