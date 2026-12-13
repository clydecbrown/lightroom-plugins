local t = require "lrtest"
local Follower = require "Follower"
local RealPath = require "RealPath"

local INDEX = { photos = { U1 = "p1", U2 = "p2", U3 = "p3" }, collections = { ["/cat/x.lrcat:7"] = "alb7" } }

local function copy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = copy(x) end
  return c
end

-- a simulated Chromaforge: commands change its state, `library.state` and `ui.inspect` read it back
local function fake_cf()
  local cf = {
    calls = {}, fail = {},
    st = { selection = { ids = { "p1" }, active = "p1" }, source = { kind = "all" }, sourceLabel = "All Photographs" },
    ui = { module = "library", view = "squareGrid" },
  }
  function cf.execute(cmd, params)
    cf.calls[#cf.calls + 1] = cmd
    if cf.fail[cmd] then return nil, cf.fail[cmd] end
    if cmd == "library.info" then return { path = "/lib" } end
    if cmd == "library.state" then return copy(cf.st) end
    if cmd == "library.folders" then return {} end
    if cmd == "library.select" then cf.st.selection = { ids = copy(params.ids), active = params.active } end
    if cmd == "module.switch" then cf.ui.module = params.module end
    if cmd == "library.source" then
      cf.st.source = params.kind == "album" and { kind = "album", id = params.id } or { kind = "all" }
    end
    return {}
  end
  function cf.call(method)
    cf.calls[#cf.calls + 1] = method
    if method == "ui.inspect" then return { ui = copy(cf.ui) } end
    return nil, "unknown"
  end
  function cf.count(cmd)
    local n = 0
    for _, c in ipairs(cf.calls) do if c == cmd then n = n + 1 end end
    return n
  end
  return cf
end

-- a simulated LrC
local function fake_lrc()
  local l = { applied = {}, state = { module = "library", active = "U1", selected = { "U1" }, source = { kind = "all", key = "all", name = "All" } } }
  function l.read() return copy(l.state) end
  function l.apply(st)
    l.applied[#l.applied + 1] = copy(st)
    for _, k in ipairs { "module", "active", "selected", "view" } do
      if st[k] ~= nil then l.state[k] = copy(st[k]) end
    end
    if st.source and st.source.kind ~= "collection" then l.state.source = copy(st.source) end
    return copy(l.state)
  end
  return l
end

local function rig(opts)
  opts = opts or {}
  local now = 0
  local r = { cf = fake_cf(), lrc = fake_lrc(), logs = {} }
  r.index = opts.index == nil and INDEX or opts.index
  r.f = Follower.new {
    lrc = r.lrc, cf = r.cf, direction = opts.direction or "both", clock = function() return now end,
    real = RealPath.new(function(list) local m = {} for _, p in ipairs(list) do m[p] = p end return m end),
    load_index = function(path) r.index_path = path; return r.index, "no index" end,
    log = function(ev, f) r.logs[#r.logs + 1] = { ev, f } end,
  }
  function r.tick(seconds)
    now = now + (seconds or 1)
    r.f:tick()
  end
  return r
end

t.test("the library path from library.info finds the import index; no index means no syncing", function()
  local r = rig()
  r.tick()
  t.eq(r.index_path, "/lib/Interop/lightroom-index.json")
  t.eq(r.f.ready, true)
  local bad = rig { index = false }
  bad.tick()
  t.eq(bad.f.ready, false)
  t.eq(bad.f.problem, "no index")
  bad.lrc.state.selected = { "U2" }
  bad.lrc.state.active = "U2"
  bad.tick()
  t.eq(bad.cf.count("library.select"), 0)
end)

t.test("a selection change in LrC reaches Chromaforge as mapped ids", function()
  local r = rig()
  r.tick()
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2", "U3" }
  r.tick()
  t.eq(r.cf.st.selection.active, "p2")
  t.eq(table.concat(r.cf.st.selection.ids, ","), "p2,p3")
  t.eq(r.f.stats.to_cf, 1)
end)

t.test("a change in Chromaforge reaches LrC as uuids", function()
  local r = rig()
  r.tick()
  r.cf.st.selection = { ids = { "p3" }, active = "p3" }
  r.tick()
  local last = r.lrc.applied[#r.lrc.applied]
  t.eq(last.active, "U3")
  t.eq(last.selected[1], "U3")
end)

t.test("applying does not echo back: nothing flows after the other side settles", function()
  local r = rig()
  r.tick()
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.tick()
  local applied_before, selects = #r.lrc.applied, r.cf.count("library.select")
  for _ = 1, 5 do r.tick() end
  t.eq(#r.lrc.applied, applied_before)
  t.eq(r.cf.count("library.select"), selects)
  r.cf.st.selection = { ids = { "p1" }, active = "p1" }
  r.tick()
  for _ = 1, 5 do r.tick() end
  t.eq(r.lrc.state.active, "U1")
  t.eq(r.cf.count("library.select"), selects) -- LrC's apply didn't bounce back to Chromaforge
end)

t.test("at connect the LrC state leads in both mode; with direction follow Chromaforge leads", function()
  local r = rig()
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.tick()
  t.eq(r.cf.st.selection.active, "p2")
  local f = rig { direction = "follow" }
  f.cf.st.selection = { ids = { "p3" }, active = "p3" }
  f.tick()
  t.eq(f.lrc.state.active, "U3")
  t.eq(f.cf.st.selection.active, "p3")
end)

t.test("direction follow ignores LrC changes; direction lead ignores Chromaforge changes", function()
  local f = rig { direction = "follow" }
  f.tick()
  f.lrc.state.active, f.lrc.state.selected = "U2", { "U2" }
  f.tick()
  t.eq(f.cf.st.selection.active, "p1")
  local l = rig { direction = "lead" }
  l.tick()
  l.cf.st.selection = { ids = { "p3" }, active = "p3" }
  l.tick()
  t.eq(#l.lrc.applied, 0)
  -- LrC later moves to the photo Chromaforge started on: still sent, because Chromaforge really is elsewhere
  l.lrc.state.active, l.lrc.state.selected = "U2", { "U2" }
  l.tick()
  l.lrc.state.active, l.lrc.state.selected = "U1", { "U1" }
  l.tick()
  t.eq(l.cf.st.selection.active, "p1")
end)

t.test("a source Chromaforge can't take stays local: no revert, nothing sent back", function()
  local r = rig()
  r.tick()
  r.lrc.state.source = { kind = "collection", key = "/cat/x.lrcat:99", name = "Mystery" }
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.tick()
  t.eq(r.cf.st.selection.active, "p2") -- the rest still applied
  local before = #r.lrc.applied
  for _ = 1, 5 do r.tick() end
  t.eq(#r.lrc.applied, before)
  t.eq(r.lrc.state.source.key, "/cat/x.lrcat:99")
end)

t.test("a Chromaforge command that errors is logged, not thrown, and the loop goes on", function()
  local r = rig()
  r.tick()
  r.cf.fail["library.select"] = "boom"
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.tick()
  r.cf.fail["library.select"] = nil
  r.lrc.state.active, r.lrc.state.selected = "U3", { "U3" }
  r.tick()
  t.eq(r.cf.st.selection.active, "p3")
end)

t.test("both apps changing in one pass: LrC's change wins and the stale Chromaforge read is not applied", function()
  local r = rig()
  r.tick()
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.cf.st.selection = { ids = { "p3" }, active = "p3" }
  r.tick()
  t.eq(r.cf.st.selection.active, "p2")
  t.eq(#r.lrc.applied, 0)
  for _ = 1, 3 do r.tick() end
  t.eq(r.lrc.state.active, "U2")
end)

t.test("unreadable Chromaforge state is skipped for that tick", function()
  local r = rig()
  r.tick()
  r.cf.fail["library.state"] = "busy"
  r.tick()
  r.cf.fail["library.state"] = nil
  r.tick()
  t.eq(r.f.ready, true)
end)

t.done()
