-- The brain of "follow Chromaforge": keeps LrC and Chromaforge in step, one blocking pass at a time. Plain Lua 5.1,
-- no SDK: everything it touches is passed in, so it is tested against simulated apps.
--
--   Follower.new {
--     lrc = { read = fn() -> snapshot, apply = fn(snapshot) -> actual snapshot,
--             uuids = fn() -> { uuid, ... }  (optional: every photo in the catalog, for the catalog check) },
--     cf = { execute = fn(command, params) -> result|nil, err,  call = fn(method, params) -> result|nil, err },
--     real = RealPath, load_index = fn(path) -> index table | nil, err, direction = "both"|"follow"|"lead",
--     clock = fn, log = fn(event, fields) }
--   f:tick()    one pass: read both apps, send what changed where it should go. Call about every 100 ms.
--   f:reset()   the connection to Chromaforge was lost: forget the mapping and the sync state (it reconnects fresh)
--
-- Each app has its own Sync (echo and ordering rules, see Sync.lua). LrC's changes become snapshots that Chromaforge's
-- Sync accepts or drops, and the other way round; after an apply the real resulting state is recorded, so a part that
-- didn't take stays where it is instead of being reported back as a change (which made the other app revert).
local CfApply = require "CfApply"
local CfState = require "CfState"
local Messages = require "Messages"
local Mapping = require "Mapping"
local Snapshot = require "Snapshot"
local Source = require "SourceKey"
local Sync = require "Sync"

local M = {}
M.__index = M

local RETRY_LOAD = 5 -- seconds between tries to find the import index
local RECHECK_LIBRARY = 5 -- seconds between checks that Chromaforge still has the same library open
local MATCH_SHARE = 0.9 -- of LrC's photos, at least this share must be in the import index
local PERF_EVERY = 10 -- seconds between perf lines
local SETTLE = 0.25 -- seconds after an LrC apply before its real state is read back (inside the 0.5 s quiet window)

local function ms(seconds) return math.floor(seconds * 1000 + 0.5) end

function M.new(o)
  local self = setmetatable({
    lrc = o.lrc, cf = o.cf, real = o.real, load_index = o.load_index, direction = o.direction or "both",
    clock = o.clock or os.time, log = o.log or function() end, quiet = o.quiet or 0.5, epoch = o.epoch or 0,
  }, M)
  self:reset()
  return self
end

function M:reset()
  self.ready, self.seeded, self.problem, self.mapping, self.retry_at = false, false, nil, nil, -math.huge
  self.library, self.recheck_at = nil, math.huge
  self.lrc_uuids, self.cf_module = nil, nil
  self.forward = nil -- a change just applied to LrC, for the Hub to send on
  self.seen_view, self.view_changed = nil, nil -- grid or loupe as last seen in the other app
  self.sl = Sync.new { origin = "lrc", quiet = self.quiet, clock = self.clock, epoch = self.epoch }
  self.sc = Sync.new { origin = "cf", quiet = self.quiet, clock = self.clock, epoch = self.epoch }
  self.stats = {
    to_cf = 0, to_lrc = 0, unmapped = 0, mismatches = 0, errors = 0, last_to_cf_ms = 0, last_to_lrc_ms = 0,
  }
  self.perf, self.settle = nil, nil
end

-- Tick cost and what woke the loop, summed over PERF_EVERY seconds and logged as one `perf` line.
function M:note_tick(read_ms, kind)
  local now = self.clock()
  local p = self.perf
  if not p then
    p = { start = now, ticks = 0, sum = 0, max = 0, polled = 0, nudged = 0 }
    self.perf = p
  end
  p.ticks, p.sum, p.max = p.ticks + 1, p.sum + read_ms, math.max(p.max, read_ms)
  if kind == "nudge" then p.nudged = p.nudged + 1 else p.polled = p.polled + 1 end
  if now - p.start >= PERF_EVERY then
    self.log("perf", {
      ticks = p.ticks, read_avg_ms = math.floor(p.sum / p.ticks + 0.5), read_max_ms = p.max,
      polled = p.polled, nudged = p.nudged,
    })
    self.perf = nil
  end
end

function M:realfn()
  return function(p) return self.real:real(p) end
end

local function catalog_paths(index)
  local out = {}
  if type(index) == "table" and type(index.collections) == "table" then
    for key in pairs(index.collections) do
      local path = tostring(key):match("^(.*):%d+$")
      if path then out[#out + 1] = path end
    end
  end
  return out
end

function M:load()
  if self.clock() < self.retry_at then return false end
  local info, err = self.cf.execute("library.info")
  if type(info) ~= "table" or type(info.path) ~= "string" then
    self.problem = err or ((self.app or "Chromaforge") .. " did not report its library path")
    self.retry_at = self.clock() + RETRY_LOAD
    return false
  end
  local index, why = self.load_index(info.path .. "/Interop/lightroom-index.json")
  if type(index) ~= "table" then
    self.problem = why or "no Lightroom import index in this library"
    self.retry_at = self.clock() + RETRY_LOAD
    self.log("index-missing", { why = self.problem })
    return false
  end
  self.real:prime(catalog_paths(index))
  local mapping = Mapping.new(index, self:realfn())
  local matched, total
  if self.lrc.uuids then
    -- LrC's photo list is read once per connection; the index is read again on every try
    self.lrc_uuids = self.lrc_uuids or self.lrc.uuids()
    matched, total = mapping:overlap(self.lrc_uuids)
    if total > 0 and matched < total * MATCH_SHARE then
      local app = self.app or "Chromaforge"
      self.problem = "the catalogs don't match: " .. app .. "'s library knows " .. matched .. " of " .. total
        .. " photos in this catalog"
      self.retry_at = self.clock() + RETRY_LOAD
      self.log("catalog-mismatch", { matched = matched, total = total, library = info.path })
      return false
    end
  end
  self.mapping = mapping
  self.ready, self.problem = true, nil
  self.library, self.recheck_at = info.path, self.clock() + RECHECK_LIBRARY
  self.log("mapping-loaded", { library = info.path, matched = matched, total = total })
  return true
end

-- Chromaforge can open another library while connected; its import index (and so the mapping) is per library.
-- Returns true when the library changed and the follower was reset (the next tick loads the new index).
function M:library_changed()
  if self.clock() < self.recheck_at then return false end
  self.recheck_at = self.clock() + RECHECK_LIBRARY
  local info = self.cf.execute("library.info")
  if type(info) ~= "table" or type(info.path) ~= "string" or info.path == self.library then return false end
  self.log("library-changed", { library = info.path })
  self:reset()
  return true
end

function M:read_cf()
  local ls, e1 = self.cf.execute("library.state")
  local ui, e2 = self.cf.call("ui.inspect")
  if type(ls) ~= "table" or type(ui) ~= "table" then
    self.stats.errors = self.stats.errors + 1
    self.log("cf-read-failed", { err = e1 or e2 })
    return nil
  end
  if type(ls.libraryFolder) == "string" then self.real:prime { ls.libraryFolder } end
  local state = CfState.read(ls, ui, self.mapping, self:realfn(), self.cf_module)
  if state then self.stats.unmapped, self.cf_module = state.missing, state.module end
  return state
end

local function folder_paths(nodes, out)
  for _, n in ipairs(type(nodes) == "table" and nodes or {}) do
    if type(n) == "table" then
      if type(n.path) == "string" then out[#out + 1] = n.path end
      folder_paths(n.children, out)
    end
  end
  return out
end

-- Adds the timing fields: what woke the loop, the two reads, the apply with its read-back, and `lag_ms`, an upper bound
-- on change-to-applied (the wait before the tick, which for a poll is up to one interval, plus the tick itself).
local function describe(state)
  local src = state.source
  local where = "-"
  if type(src) == "table" then
    where = src.kind == "all" and "all" or (tostring(src.kind) .. ":" .. tostring(src.key))
  end
  local text = string.format("module=%s active=%s n=%d src=%s", tostring(state.module), tostring(state.active),
    #(state.selected or {}), where)
  return text:gsub(" ", "_"):sub(1, 140)
end

function M:timing(fields, dir, ctx, apply_start)
  fields.dir, fields.wake = dir, ctx.wake.kind
  fields.read_ms = ctx.read_ms
  fields.apply_ms = ms(self.clock() - apply_start)
  fields.total_ms = fields.read_ms + fields.apply_ms
  fields.lag_ms = fields.total_ms + ms(ctx.wake.since or 0)
end

-- When a part of the state didn't take, say what was wanted and what it is now (kept local, never reported back).
-- What differs between what was wanted and what the app shows. A source the app can't take in its current module
-- (see SourceKey.applies_in) is skipped on purpose, so it isn't counted as a part that failed to apply.
local function applied_diff(wanted, actual)
  local diff = Snapshot.changes(wanted, actual)
  if Source.applies_in(wanted.module, wanted.source) then return diff end
  local out = {}
  for _, name in ipairs(diff) do
    if name ~= "source" then out[#out + 1] = name end
  end
  return out
end

local function note_mismatch(fields, wanted, actual, diff)
  if #diff == 0 or not actual then return end
  fields.want, fields.got = describe(wanted), describe(actual)
end

-- The other app as CfApply expects it.
function M:client()
  return {
    execute = function(_, command, params, cb)
      local r, e = self.cf.execute(command, params)
      cb(r, e)
    end,
    call = function(_, method, params, cb)
      local r, e = self.cf.call(method, params)
      cb(r, e)
    end,
  }
end

-- Sends on a change another app has just made to LrC, without waiting for LrC to settle and be read back. If LrC ends
-- up somewhere else, the next tick sees that difference and sends it too.
function M:send_on(state)
  if not self.ready or not self.seeded or self.direction == "follow" then return end
  local t0 = self.clock()
  local snap = self.sl:local_state(state)
  local wanted = snap and self.sc:remote(snap)
  if not wanted then return end
  local current = self:read_cf()
  if current then
    self:apply_cf(wanted, current, { wake = { kind = "forward" }, read_ms = ms(self.clock() - t0) })
  end
end

-- Shows grid or loupe in the other app without going through LrC, which can't report which of the two it shows.
function M:show_view(view)
  if not self.ready or self.direction == "follow" then return end
  local current = self:read_cf()
  if not current or current.module ~= "library" or not current.view or current.view == view then return end
  local state = { module = "library", view = view, selected = {} }
  CfApply.run(self:client(), self.mapping, state, { current = current }, function() end)
  local actual = self:read_cf()
  if actual then
    self.sc:applied(actual)
    self.seen_view = actual.view or self.seen_view
  end
end

function M:apply_cf(state, current, ctx)
  local a0 = self.clock()
  self.sc:applied(state)
  if state.source and state.source.kind == "folder" then
    self.real:prime(folder_paths(self.cf.execute("library.folders"), {}))
  end
  local result
  CfApply.run(self:client(), self.mapping, state, { realpath = self:realfn(), current = current },
    function(r) result = r end)
  local cmd_ms = ms(self.clock() - a0)
  local actual = self:read_cf()
  self.sc:applied(actual or state)
  if actual then self.seen_view = actual.view or self.seen_view end
  self.stats.to_cf = self.stats.to_cf + 1
  local diff = actual and applied_diff(state, actual) or {}
  if #diff > 0 then self.stats.mismatches = self.stats.mismatches + 1 end
  local fields = { mismatch = table.concat(diff, "+") }
  for k, v in pairs(result or {}) do fields[k] = v end
  fields.cmd_ms = cmd_ms
  fields.what = Messages.brief(state)
  note_mismatch(fields, state, actual, diff)
  self:timing(fields, "lrc>cf", ctx, a0)
  self.stats.last_to_cf_ms = fields.lag_ms
  self.log("applied-cf", fields)
end

function M:apply_lrc(state, ctx)
  local a0 = self.clock()
  self.sl:applied(state)
  local res = self.lrc.apply(state)
  -- no waiting here: the real state is read on the first tick after SETTLE (see settle_check)
  self.settle = { state = state, due = self.clock() + SETTLE }
  self.forward = state
  self.stats.to_lrc = self.stats.to_lrc + 1
  local fields = { what = Messages.brief(state) }
  if type(res) == "table" and type(res.cmd_ms) == "number" then fields.cmd_ms = res.cmd_ms end
  self:timing(fields, "cf>lrc", ctx, a0)
  self.stats.last_to_lrc_ms = fields.lag_ms
  self.log("applied-lrc", fields)
end

-- Once LrC has had time to settle after an apply, record what it really shows. A part that didn't take (a source LrC
-- can't open) is then LrC's own state, kept local, not reported back to Chromaforge as a change.
function M:settle_check(lrc_state)
  local s = self.settle
  if not s or self.clock() < s.due then return end
  self.settle = nil
  self.sl:record(lrc_state)
  local diff = applied_diff(s.state, lrc_state)
  local fields = { mismatch = table.concat(diff, "+") }
  note_mismatch(fields, s.state, lrc_state, diff)
  if #diff > 0 then self.stats.mismatches = self.stats.mismatches + 1 end
  self.log("settled-lrc", fields)
end

function M:tick(wake)
  wake = wake or { kind = "poll", since = 0 }
  if not self.ready and not self:load() then return end
  if self:library_changed() then return end
  local t0 = self.clock()
  local cf_state = self:read_cf()
  if not cf_state then return end
  local lrc_state = self.lrc.read()
  if type(lrc_state) ~= "table" then return end
  self:settle_check(lrc_state)
  local ctx = { wake = wake, read_ms = ms(self.clock() - t0) }
  self:note_tick(ctx.read_ms, wake.kind)

  if not self.seeded then
    -- the app that doesn't lead at connect is recorded as it is, so the leader's state is what gets applied
    if self.direction == "follow" then self.sl:local_state(lrc_state) else self.sc:local_state(cf_state) end
    self.seeded = true
  end

  -- both are always evaluated so each Sync tracks its app; direction only decides what is forwarded
  local to_cf = self.sl:local_state(lrc_state)
  local to_lrc = self.sc:local_state(cf_state)
  local applied_cf = false
  if to_cf and self.direction ~= "follow" then
    local state = self.sc:remote(to_cf)
    if state then
      self:apply_cf(state, cf_state, ctx)
      applied_cf = true
    end
  end
  -- what was read from Chromaforge is out of date once it has been changed
  if to_lrc and not applied_cf and self.direction ~= "lead" then
    local state = self.sl:remote(to_lrc)
    if state then self:apply_lrc(state, ctx) end
  end
  if not applied_cf then self:check_view(cf_state, lrc_state) end
end

-- LrC can't report grid or loupe, so a change between them doesn't show as a difference from LrC's state. It is
-- noticed in the other app instead, applied to LrC, and left in `view_changed` for the Hub to pass on.
function M:check_view(cf_state, lrc_state)
  local view, before = cf_state.view, self.seen_view
  if not view then return end
  self.seen_view = view
  if not before or before == view or self.direction == "lead" then return end
  if lrc_state.module ~= "library" and not (self.settle and self.settle.state.module == "library") then return end
  self.lrc.apply { module = "library", view = view, selected = {} }
  self.view_changed = view
end

return M
