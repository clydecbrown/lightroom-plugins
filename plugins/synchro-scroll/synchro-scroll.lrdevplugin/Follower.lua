-- The brain of "follow Chromaforge": keeps LrC and Chromaforge in step, one blocking pass at a time. Plain Lua 5.1,
-- no SDK: everything it touches is passed in, so it is tested against simulated apps.
--
--   Follower.new {
--     lrc = { read = fn() -> snapshot, apply = fn(snapshot) -> actual snapshot },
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
local Mapping = require "Mapping"
local Snapshot = require "Snapshot"
local Sync = require "Sync"

local M = {}
M.__index = M

local RETRY_LOAD = 5 -- seconds between tries to find the import index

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
  self.sl = Sync.new { origin = "lrc", quiet = self.quiet, clock = self.clock, epoch = self.epoch }
  self.sc = Sync.new { origin = "cf", quiet = self.quiet, clock = self.clock, epoch = self.epoch }
  self.stats = { to_cf = 0, to_lrc = 0, unmapped = 0, mismatches = 0, errors = 0 }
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
    self.problem = err or "Chromaforge did not report its library path"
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
  self.mapping = Mapping.new(index, self:realfn())
  self.ready, self.problem = true, nil
  self.log("mapping-loaded", { library = info.path })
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
  local state = CfState.read(ls, ui, self.mapping, self:realfn())
  if state then self.stats.unmapped = state.missing end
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

function M:apply_cf(state, current)
  self.sc:applied(state)
  if state.source and state.source.kind == "folder" then
    self.real:prime(folder_paths(self.cf.execute("library.folders"), {}))
  end
  local client = {
    execute = function(_, command, params, cb)
      local r, e = self.cf.execute(command, params)
      cb(r, e)
    end,
  }
  local result
  CfApply.run(client, self.mapping, state, { realpath = self:realfn(), current = current }, function(r) result = r end)
  local actual = self:read_cf()
  self.sc:applied(actual or state)
  self.stats.to_cf = self.stats.to_cf + 1
  local diff = actual and Snapshot.changes(state, actual) or {}
  if #diff > 0 then self.stats.mismatches = self.stats.mismatches + 1 end
  local fields = { mismatch = table.concat(diff, "+") }
  for k, v in pairs(result or {}) do fields[k] = v end
  self.log("applied-cf", fields)
end

function M:apply_lrc(state)
  self.sl:applied(state)
  local actual = self.lrc.apply(state)
  if type(actual) == "table" then self.sl:applied(actual) end
  self.stats.to_lrc = self.stats.to_lrc + 1
  local diff = type(actual) == "table" and Snapshot.changes(state, actual) or {}
  if #diff > 0 then self.stats.mismatches = self.stats.mismatches + 1 end
  self.log("applied-lrc", { mismatch = table.concat(diff, "+") })
end

function M:tick()
  if not self.ready and not self:load() then return end
  local cf_state = self:read_cf()
  if not cf_state then return end
  local lrc_state = self.lrc.read()
  if type(lrc_state) ~= "table" then return end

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
      self:apply_cf(state, cf_state)
      applied_cf = true
    end
  end
  -- what was read from Chromaforge is out of date once it has been changed
  if to_lrc and not applied_cf and self.direction ~= "lead" then
    local state = self.sl:remote(to_lrc)
    if state then self:apply_lrc(state) end
  end
end

return M
