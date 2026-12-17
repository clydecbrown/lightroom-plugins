local t = require "lrtest"
local Mapping = require "Mapping"
local CfApply = require "CfApply"

local function real(p) return (p:gsub("^/tmp/", "/private/tmp/")) end
local M = Mapping.new({ photos = { U1 = "p1", U2 = "p2" }, collections = { ["/cat/x.lrcat:7"] = "alb7" } }, real)

-- a client that answers every command at once, from a table; records the order
local function client(answers)
  local c = { calls = {} }
  function c:execute(cmd, params, cb)
    self.calls[#self.calls + 1] = { cmd = cmd, params = params }
    local a = answers and answers[cmd]
    if type(a) == "function" then a = a(params) end
    if a == nil then a = { ok = true } end
    if a.err then cb(nil, a.err) else cb(a.result or {}) end
  end
  function c:names()
    local out = {}
    for _, x in ipairs(self.calls) do out[#out + 1] = x.cmd end
    return table.concat(out, ",")
  end
  return c
end

local function run(c, state, current)
  local result
  CfApply.run(c, M, state, { realpath = real, current = current }, function(r) result = r end)
  return result
end

t.test("module, then source, then selection, then view", function()
  local c = client()
  local r = run(c, {
    module = "library", view = "loupe", active = "U1", selected = { "U1" },
    source = { kind = "collection", key = "/cat/x.lrcat:7" },
  }, { module = "develop" })
  t.eq(c:names(), "module.switch,library.source,library.select,view.detail")
  t.eq(c.calls[2].params.kind, "album")
  t.eq(c.calls[2].params.id, "alb7")
  t.eq(c.calls[3].params.ids[1], "p1")
  t.eq(c.calls[3].params.active, "p1")
  t.eq(c.calls[3].params.mode, "replace")
  t.eq(r.module, "ok")
  t.eq(r.select, "ok")
end)

t.test("a module or source that already matches is not sent again", function()
  local c = client()
  run(c, { module = "library", selected = { "U1" }, source = { kind = "all", key = "all" } },
    { module = "library", source = { kind = "all", key = "all" } })
  t.eq(c:names(), "library.select")
end)

t.test("a folder is found in library.folders by resolved path", function()
  local c = client { ["library.folders"] = { result = {
    { selectable = false, path = "/tmp", children = { { selectable = true, path = "/tmp/pics", children = {} } } },
  } } }
  local r = run(c, { module = "library", source = { kind = "folder", key = "/private/tmp/pics" }, selected = {} })
  t.eq(c:names(), "module.switch,library.folders,library.source")
  t.eq(c.calls[3].params.kind, "libraryFolder")
  t.eq(c.calls[3].params.path, "/tmp/pics")
  t.eq(r.source, "ok")
end)

t.test("an unknown folder or collection is reported and the rest still applies", function()
  local c = client { ["library.folders"] = { result = {} } }
  local r = run(c, { source = { kind = "folder", key = "/nowhere" }, selected = { "U2" } })
  t.eq(r.source, "folder not in library")
  t.eq(c:names(), "library.folders,library.select")
  local c2 = client()
  local r2 = run(c2, { source = { kind = "collection", key = "/cat/x.lrcat:99" }, selected = { "U2" } })
  t.eq(r2.source, "collection not in index")
  t.eq(c2:names(), "library.select")
end)

t.test("unmapped photos are counted; with none mapped nothing is selected", function()
  local c = client()
  local r = run(c, { selected = { "U1", "zzz" } })
  t.eq(r.unmapped, 1)
  t.eq(#c.calls[1].params.ids, 1)
  local c2 = client()
  t.eq(run(c2, { selected = { "zzz" } }).unmapped, 1)
  t.eq(c2:names(), "")
end)

t.test("a view only applies in the Library module", function()
  local c = client()
  run(c, { module = "develop", view = "grid", selected = {} })
  t.eq(c:names(), "module.switch")
end)

t.test("a failed step is recorded and does not stop the next ones", function()
  local c = client { ["module.switch"] = { err = "nope" } }
  local r = run(c, { module = "develop", selected = { "U1" } })
  t.eq(r.module, "nope")
  t.eq(r.select, "ok")
end)

t.test("an empty snapshot does nothing and still calls back", function()
  local c = client()
  local r = run(c, { selected = {} })
  t.eq(#c.calls, 0)
  t.ok(r ~= nil)
end)

t.done()

t.test("outside Library only a collection change is sent; folders and All Photographs wait for Library", function()
  local c = client()
  local r = run(c, { module = "develop", source = { kind = "collection", key = "/cat/x.lrcat:7" }, selected = {} },
    { module = "develop", source = { kind = "all", key = "all" } })
  t.ok(c:names():find("library.source", 1, true), c:names())
  t.eq(r.source, "ok")
  for _, src in ipairs { { kind = "all", key = "all" }, { kind = "folder", key = "/private/tmp/pics" } } do
    c = client()
    run(c, { module = "develop", source = src, selected = {} }, { module = "develop" })
    t.ok(not c:names():find("library.source", 1, true), c:names())
  end
end)
