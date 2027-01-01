local t = require "lrtest"
local Discover = require "Discover"
local Follower = require "Follower"
local Hub = require "Hub"
local Messages = require "Messages"
local RealPath = require "RealPath"

local INDEX = { photos = { U1 = "p1", U2 = "p2", U3 = "p3" }, collections = {} }

local function copy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = copy(x) end
  return c
end

local VIEWS = { ["view.detail"] = "detail", ["view.squareGrid"] = "squareGrid" }

local function fake_app()
  local a = {
    selects = 0, st = { selection = { ids = { "p1" }, active = "p1" }, source = { kind = "all" } },
    ui = { module = "library", view = "squareGrid" },
  }
  function a.execute(cmd, params)
    if cmd == "library.info" then return { path = "/lib" } end
    if cmd == "library.state" then return copy(a.st) end
    if cmd == "library.select" then
      a.selects = a.selects + 1
      a.st.selection = { ids = copy(params.ids), active = params.active }
    end
    if VIEWS[cmd] then a.ui.view = VIEWS[cmd] end
    return {}
  end
  function a.call(method) if method == "ui.inspect" then return { ui = copy(a.ui) } end end
  function a.pick(id) a.st.selection = { ids = { id }, active = id } end
  return a
end

local function rig()
  local now = 0
  local lrc = { state = { module = "library", active = "U1", selected = { "U1" },
    source = { kind = "all", key = "all", name = "All" } }, reads = 0, applies = 0 }
  function lrc.read() lrc.reads = lrc.reads + 1 return copy(lrc.state) end
  function lrc.apply(s)
    lrc.applies = lrc.applies + 1
      lrc.view = s.view or lrc.view
    for _, k in ipairs { "module", "active", "selected" } do if s[k] ~= nil then lrc.state[k] = copy(s[k]) end end
    return {}
  end
  local r = { lrc = lrc, a = fake_app(), b = fake_app(), up = { true, true } }
  local function follower(app, name)
    return Follower.new {
      lrc = lrc, cf = app, app = name, clock = function() return now end,
      real = RealPath.new(function(l) local m = {} for _, p in ipairs(l) do m[p] = p end return m end),
      load_index = function() return INDEX end,
    }
  end
  r.fa, r.fb = follower(r.a, "Chromaforge"), follower(r.b, "LightCraft")
  r.hub = Hub.new {
    { follower = r.fa, up = function() return r.up[1] end },
    { follower = r.fb, up = function() return r.up[2] end },
  }
  function r.tick(seconds) now = now + (seconds or 1) r.hub:tick() end
  function r.settle() for _ = 1, 6 do r.tick() end end
  return r
end

t.test("a change in either app reaches LrC and the other app, with no echo", function()
  local r = rig()
  r.settle()
  r.a.pick("p2")
  r.settle()
  t.eq(r.lrc.state.active, "U2")
  t.eq(r.b.st.selection.active, "p2")
  r.b.pick("p3")
  r.settle()
  t.eq(r.lrc.state.active, "U3")
  t.eq(r.a.st.selection.active, "p3")
  local counts = r.a.selects + r.b.selects + r.lrc.applies
  r.settle()
  t.eq(r.a.selects + r.b.selects + r.lrc.applies, counts)
end)

t.test("while LrC settles after one app's change, the other follower doesn't read it", function()
  local r = rig()
  r.settle()
  r.a.pick("p2")
  r.tick()
  t.ok(r.fa.settle, "LrC is settling")
  local reads = r.lrc.reads
  r.tick(0.1)
  t.eq(r.lrc.reads, reads + 1)
end)

t.test("the other app is sent a change at once, without waiting for LrC to settle", function()
  local r = rig()
  r.settle()
  local before = r.b.selects
  r.a.pick("p2")
  r.tick()
  t.eq(r.b.st.selection.active, "p2")
  r.settle()
  t.eq(r.b.selects, before + 1)
  r.a.ui.view = "detail"
  r.tick()
  t.eq(r.b.ui.view, "detail")
end)

t.test("when LrC ends up somewhere else, the other app is corrected to match it", function()
  local r = rig()
  r.settle()
  local apply = r.lrc.apply
  function r.lrc.apply(s) -- LrC lands on photo 3, whatever it is asked for
    apply(s)
    r.lrc.state.active, r.lrc.state.selected = "U3", { "U3" }
    return {}
  end
  r.a.pick("p2")
  r.settle()
  t.eq(r.b.st.selection.active, "p3")
  t.eq(r.a.st.selection.active, "p2") -- the app that made the change isn't pulled back
end)

t.test("a view change in one app is passed to the other", function()
  local r = rig()
  r.settle()
  r.a.ui.view = "detail"
  r.settle()
  t.eq(r.b.ui.view, "detail")
  t.eq(r.lrc.view, "loupe")
  r.b.ui.view = "squareGrid"
  r.settle()
  t.eq(r.a.ui.view, "squareGrid")
end)

t.test("an app that is down is left alone, and catches up with LrC when it arrives", function()
  local r = rig()
  r.up[2] = false
  r.settle()
  r.a.pick("p2")
  r.settle()
  t.eq(r.lrc.state.active, "U2")
  t.eq(r.b.selects, 0)
  r.up[2] = true
  r.settle()
  t.eq(r.b.st.selection.active, "p2")
end)

t.test("a link looks only for its own app", function()
  local function find(extra)
    local o = { dirs = { "/cfg" }, list = function() return { "control-token-19481" } end,
      read = function() return "abc" end, probe = function() return "alive" end }
    for k, v in pairs(extra) do o[k] = v end
    return Discover.find(o)
  end
  t.eq(find({}).port, 19481)
  local lc = find({ dirs = {}, fallback_port = 7980 })
  t.eq(lc.port, 7980)
  t.eq(lc.token, "")
end)

t.test("a link that reaches the other app is recognised", function()
  t.eq(Hub.wrong_app("Chromaforge", "ready", "Chromaforge"), false)
  t.eq(Hub.wrong_app("Chromaforge", "ready", "LightCraft"), true)
  t.eq(Hub.wrong_app("LightCraft", "ready", "Chromaforge"), true)
  t.eq(Hub.wrong_app("LightCraft", "refused"), true)
  t.eq(Hub.wrong_app("Chromaforge", "refused"), false) -- a bad token is reported as such
  t.eq(Hub.wrong_app("LightCraft", "down"), false)
end)

t.test("messages say which app a line is about, and repeats are judged per app", function()
  local m = Messages.new(10)
  m:event("applied-cf", { app = "LightCraft", what = "x" }, "t")
  m:event("applied-lrc", { app = "Chromaforge", what = "y" }, "t")
  m:event("cf-read-failed", { app = "LightCraft", err = "timeout" }, "t")
  m:event("cf-read-failed", { app = "Chromaforge", err = "timeout" }, "t")
  m:event("cf-read-failed", { app = "LightCraft", err = "timeout" }, "t")
  m:event("cf-not-found", { app = "LightCraft" }, "t")
  local rows = m:rows()
  t.eq(#rows, 5)
  t.ok(rows[1].text:find("LightCraft: x", 1, true))
  t.ok(rows[2].text:find("Chromaforge: y", 1, true))
  t.ok(rows[4].text:find("Chromaforge", 1, true))
  t.ok(rows[5].text:find("LightCraft not found", 1, true))
  m:event("mapping-loaded", { app = "LightCraft", matched = 3, total = 3 }, "t")
  t.eq(m:rows()[6].text, "t Catalogs match with LightCraft (3 of 3 photos)")
end)

t.done()
