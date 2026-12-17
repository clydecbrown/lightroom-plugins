local t = require "lrtest"
local Discover = require "Discover"

-- a fake machine: dirs -> file names, files -> contents, ports that answer
local function machine(spec)
  return {
    list = function(dir) return spec.dirs[dir] or {} end,
    read = function(path) return spec.files[path] end,
    probe = function(port) return spec.alive[port] and "alive" or "dead" end,
  }
end

local function find(spec, extra)
  local m = machine(spec)
  local o = { dirs = { "/cfg" }, list = m.list, read = m.read, probe = m.probe }
  for k, v in pairs(extra or {}) do o[k] = v end
  return Discover.find(o)
end

t.test("the port comes from the file name and the token from its contents", function()
  local r = find { dirs = { ["/cfg"] = { "lens.json", "control-token-19481" } },
    files = { ["/cfg/control-token-19481"] = "abc123\n" }, alive = { [19481] = true } }
  t.eq(r.port, 19481)
  t.eq(r.token, "abc123")
  t.eq(r.dir, "/cfg")
end)

t.test("stale token files (nobody listening) are skipped", function()
  local r = find { dirs = { ["/cfg"] = { "control-token-7000", "control-token-19481" } },
    files = { ["/cfg/control-token-7000"] = "old", ["/cfg/control-token-19481"] = "new" }, alive = { [19481] = true } }
  t.eq(r.port, 19481)
  t.eq(r.token, "new")
  t.eq(r.stale, 1)
end)

t.test("nothing found says why", function()
  local r, why = find { dirs = { ["/cfg"] = { "lens.json" } }, files = {}, alive = {} }
  t.eq(r, nil)
  t.eq(why, "no Chromaforge control port found")
  local r2, why2 = find { dirs = { ["/cfg"] = { "control-token-7000" } }, files = { ["/cfg/control-token-7000"] = "x" }, alive = {} }
  t.eq(r2, nil)
  t.eq(why2, "Chromaforge is not running with a control port")
end)

t.test("an unreadable or empty token file is skipped", function()
  local r = find { dirs = { ["/cfg"] = { "control-token-1", "control-token-2" } },
    files = { ["/cfg/control-token-2"] = "  \n" }, alive = { [1] = true, [2] = true } }
  t.eq(r, nil)
end)

t.test("with several live ports the last-used one wins, else the lowest, and the rest are counted", function()
  local spec = { dirs = { ["/cfg"] = { "control-token-9000", "control-token-8000" } },
    files = { ["/cfg/control-token-9000"] = "a", ["/cfg/control-token-8000"] = "b" }, alive = { [9000] = true, [8000] = true } }
  local r = find(spec)
  t.eq(r.port, 8000)
  t.eq(r.others, 1)
  t.eq(find(spec, { prefer = 9000 }).port, 9000)
end)

t.test("several settings folders are searched in order", function()
  local r = find({ dirs = { ["/a"] = {}, ["/b"] = { "control-token-5" } }, files = { ["/b/control-token-5"] = "k" },
    alive = { [5] = true } }, { dirs = { "/a", "/b" } })
  t.eq(r.dir, "/b")
end)

t.test("a token file name must be exactly control-token-<digits>", function()
  local r = find { dirs = { ["/cfg"] = { "control-token-abc", "control-token-12x", "xcontrol-token-5", "control-token-" } },
    files = {}, alive = {} }
  t.eq(r, nil)
end)

t.test("alive: only a refused or timed-out connection counts as dead", function()
  t.eq(Discover.alive_from_http({ error = { name = "The network connection was lost." } }), true)
  t.eq(Discover.alive_from_http({ error = { name = "Could not connect to the server." } }), false)
  t.eq(Discover.alive_from_http({ error = { name = "The request timed out." } }), false)
  t.eq(Discover.alive_from_http({ status = 400 }), true)
  t.eq(Discover.alive_from_http(nil), false)
end)

t.done()
