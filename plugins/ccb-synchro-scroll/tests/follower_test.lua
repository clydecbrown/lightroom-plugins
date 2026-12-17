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
    if cf.advance then cf.advance(cf.cost or 0) end
    cf.calls[#cf.calls + 1] = cmd
    if cf.fail[cmd] then return nil, cf.fail[cmd] end
    if cmd == "library.info" then return { path = cf.path or "/lib" } end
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
    if cf.advance then cf.advance(cf.cost or 0) end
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
    if l.advance then l.advance(l.cost or 0) end
    l.cmd_ms = l.cmd_ms or nil
    l.applied[#l.applied + 1] = copy(st)
    for _, k in ipairs { "module", "active", "selected", "view" } do
      if st[k] ~= nil then l.state[k] = copy(st[k]) end
    end
    if st.source and st.source.kind ~= "collection" then l.state.source = copy(st.source) end
    return { cmd_ms = l.cmd_ms }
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
  function r.advance(seconds) now = now + seconds end
  r.cf.advance, r.lrc.advance = r.advance, r.advance
  function r.tick(seconds, wake)
    now = now + (seconds or 1)
    r.f:tick(wake)
  end
  function r.logged(ev)
    local out = {}
    for _, l in ipairs(r.logs) do if l[1] == ev then out[#out + 1] = l[2] end end
    return out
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

t.test("every apply logs its direction, what woke the loop, and where the time went", function()
  local r = rig()
  r.tick()
  r.cf.cost = 0.010
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.tick(1, { kind = "nudge", since = 0.02 })
  local a = r.logged("applied-cf")[1]
  t.eq(a.dir, "lrc>cf")
  t.eq(a.wake, "nudge")
  t.ok(type(a.what) == "string" and a.what:find("1 photo", 1, true), "what was sent, in words: " .. tostring(a.what))
  t.ok(a.read_ms >= 20, "two reads at 10 ms each, got " .. tostring(a.read_ms))
  t.ok(a.apply_ms >= 30, "select plus the read back, got " .. tostring(a.apply_ms))
  t.eq(a.total_ms, a.read_ms + a.apply_ms)
  t.eq(a.lag_ms, a.total_ms + 20)
  r.cf.cost = 0
  r.lrc.cost = 0.050
  r.cf.st.selection = { ids = { "p3" }, active = "p3" }
  r.tick(1, { kind = "poll", since = 0.1 })
  local b = r.logged("applied-lrc")[1]
  t.eq(b.dir, "cf>lrc")
  t.eq(b.wake, "poll")
  t.ok(type(b.what) == "string" and b.what:find("photo", 1, true), "what was received, in words: " .. tostring(b.what))
  t.ok(b.apply_ms >= 50)
  t.eq(b.mismatch, nil) -- judged later, once LrC has settled
  t.eq(r.f.stats.last_to_lrc_ms, b.lag_ms)
end)

t.test("cmd_ms is when the commands returned, before the read-back; a mismatch says what was wanted and what happened", function()
  local r = rig()
  r.tick()
  r.cf.cost = 0.010
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.lrc.state.source = { kind = "collection", key = "/cat/x.lrcat:99", name = "Mystery" }
  r.tick()
  local a = r.logged("applied-cf")[1]
  t.ok(a.cmd_ms < a.apply_ms, "the read-back (3 calls... 20 ms) comes after the commands")
  t.ok(a.cmd_ms >= 10)
  t.ok(a.mismatch:find("source", 1, true))
  t.ok(a.want:find("collection:/cat/x.lrcat:99", 1, true), a.want)
  t.ok(a.got:find("src=all", 1, true), a.got)
  r.cf.cost = 0
  r.lrc.cmd_ms = 123
  r.cf.st.selection = { ids = { "p3" }, active = "p3" }
  r.tick(2)
  t.eq(r.logged("applied-lrc")[1].cmd_ms, 123)
  -- no mismatch, no want/got noise
  r.tick(2)
  r.cf.st.selection = { ids = { "p1" }, active = "p1" }
  r.tick(2)
  t.eq(r.logged("applied-lrc")[2].want, nil)
end)

t.test("an LrC apply returns at once; the actual state is recorded 0.25 s later, and a part that didn't take stays local", function()
  local r = rig()
  r.tick()
  -- Chromaforge moves to a photo and an album LrC can't open (the fake LrC ignores collection sources)
  r.cf.st.selection = { ids = { "p3" }, active = "p3" }
  r.cf.st.source = { kind = "album", id = "alb7" }
  r.tick(1)
  t.eq(#r.logged("applied-lrc"), 1)
  t.eq(#r.logged("settled-lrc"), 0)
  r.tick(0.1)
  t.eq(#r.logged("settled-lrc"), 0) -- not due yet
  r.tick(0.2)
  local st = r.logged("settled-lrc")
  t.eq(#st, 1)
  t.ok(st[1].mismatch:find("source", 1, true), st[1].mismatch)
  t.ok(st[1].want:find("collection:", 1, true))
  t.eq(r.f.stats.mismatches, 1)
  -- and nothing flows back to Chromaforge afterwards
  local selects = r.cf.count("library.select")
  for _ = 1, 6 do r.tick(0.2) end
  t.eq(r.cf.count("library.select"), selects)
  t.eq(r.cf.st.source.kind, "album")
end)

t.test("a user change inside the settle window is not echoed, and one after it is sent", function()
  local r = rig()
  r.tick()
  r.cf.st.selection = { ids = { "p3" }, active = "p3" }
  r.tick(1)
  t.eq(r.lrc.state.active, "U3")
  r.tick(0.3)
  t.eq(#r.logged("settled-lrc"), 1)
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.tick(0.1) -- 0.4 s after the apply, inside the 0.5 s quiet window: held
  t.eq(r.cf.st.selection.active, "p3")
  r.tick(0.2) -- 0.6 s: the window is over, the held change goes out
  t.eq(r.cf.st.selection.active, "p2")
end)

t.test("a perf line every 10 s: ticks, read cost, and what woke the loop", function()
  local r = rig()
  r.cf.cost = 0.004
  for i = 1, 12 do r.tick(1, { kind = i % 4 == 0 and "nudge" or "poll", since = 0.1 }) end
  local perf = r.logged("perf")
  t.ok(#perf >= 1)
  t.ok(perf[1].ticks >= 9)
  t.ok(perf[1].read_avg_ms >= 8)
  t.ok(perf[1].read_max_ms >= perf[1].read_avg_ms)
  t.eq(perf[1].nudged + perf[1].polled, perf[1].ticks)
end)

t.test("a library switched inside a running Chromaforge is noticed within 5 s and its index is loaded", function()
  local r = rig()
  r.tick()
  t.eq(#r.logged("mapping-loaded"), 1)
  r.tick(2)
  t.eq(r.cf.count("library.info"), 1)
  r.cf.path = "/lib2"
  r.tick(4) -- 6 s after the load
  t.eq(#r.logged("library-changed"), 1)
  r.tick()
  t.eq(r.index_path, "/lib2/Interop/lightroom-index.json")
  t.eq(#r.logged("mapping-loaded"), 2)
  r.tick(6) -- same library again: only the periodic check, no reload
  t.eq(#r.logged("mapping-loaded"), 2)
end)

t.test("a failed library.info check changes nothing", function()
  local r = rig()
  r.tick()
  r.cf.fail["library.info"] = "busy"
  r.tick(6)
  t.eq(r.f.ready, true)
  t.eq(#r.logged("library-changed"), 0)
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

t.test("the catalog check: a library that knows most of LrC's photos matches and the counts are logged", function()
  local r = rig()
  r.lrc.uuids = function() return { "U1", "U2", "U3", "U4" } end
  r.tick()
  t.eq(r.f.ready, false) -- 3 of 4 is below the threshold
  local ok = rig()
  ok.lrc.uuids = function() return { "u1", "U2", "U3" } end
  ok.tick()
  t.eq(ok.f.ready, true)
  local l = ok.logged("mapping-loaded")[1]
  t.eq(l.matched, 3)
  t.eq(l.total, 3)
end)

t.test("a library of other photos is refused on every attempt, and LrC's photos are listed once", function()
  local r = rig()
  local lists = 0
  r.lrc.uuids = function() lists = lists + 1; return { "X1", "X2", "X3", "X4", "X5", "X6", "X7", "X8", "X9", "U1" } end
  r.tick()
  t.eq(r.f.ready, false)
  t.ok(r.f.problem:find("don't match", 1, true))
  local first = r.logged("catalog-mismatch")[1]
  t.eq(first.matched, 1)
  t.eq(first.total, 10)
  r.tick(6)
  r.tick(6)
  t.eq(#r.logged("catalog-mismatch"), 3)
  t.eq(lists, 1)
  r.lrc.state.selected = { "U2" }
  r.tick()
  t.eq(r.cf.count("library.select"), 0)
end)

t.test("an empty catalog can't be told apart from a match, so it syncs", function()
  local r = rig()
  r.lrc.uuids = function() return {} end
  r.tick()
  t.eq(r.f.ready, true)
end)

t.test("a folder change in Develop, which can't be applied there, is not reported as a mismatch", function()
  local r = rig()
  r.tick()
  r.lrc.state.module = "develop"
  r.lrc.state.active, r.lrc.state.selected = "U2", { "U2" }
  r.lrc.state.source = { kind = "folder", key = "/pics", name = "pics" }
  r.tick()
  local a = r.logged("applied-cf")[1]
  t.ok(a, "the selection still went across")
  t.eq(a.mismatch, "")
  t.eq(r.f.stats.mismatches, 0)
end)
