-- Keeps two apps' navigation in step without echo. One instance per app. Plain Lua 5.1, no SDK calls.
--
--   local s = Sync.new { origin = "lrc", quiet = 0.5, clock = function() return seconds end, epoch = 123 }
--   s:local_state(state)  -> a snapshot to send ({origin, epoch, seq, ...state}), or nil (nothing new), or nil, "quiet"
--                            (changed, but within the quiet window after applying: ask again later)
--   s:remote(snapshot)    -> the sanitized state to apply, or nil (own origin, stale, or already our state)
--   s:record(state)       -- after settling: the state the app really ended up in (quiet window unchanged)
--   s:applied(state)      -- call right after applying a remote state: it becomes "the last synced state" and
--                            local changes are held for `quiet` seconds while the app settles
--
-- Echo: after `applied`, the app's own observers report the applied state back. It equals the last synced state, so
-- nothing is sent. If the app ends up somewhere else (a photo wasn't found), the difference is reported once the quiet
-- window ends, which also corrects the other side.
local Snapshot = require "Snapshot"

local M = {}
M.__index = M

local function copy(state)
  local c = {}
  for k, v in pairs(state) do
    if type(v) == "table" then
      local t = {}
      for k2, v2 in pairs(v) do t[k2] = v2 end
      c[k] = t
    else
      c[k] = v
    end
  end
  return c
end

function M.new(opts)
  opts = opts or {}
  return setmetatable({
    origin = opts.origin or "lrc",
    quiet = opts.quiet or 0.5,
    clock = opts.clock or os.time,
    epoch = opts.epoch or 0,
    max_selected = opts.max_selected or 5000,
    seq = 0,
    last = nil,
    quiet_until = -math.huge,
    peers = {},
  }, M)
end

function M:local_state(state)
  if self.last ~= nil and Snapshot.equal(state, self.last) then return nil end
  if self.clock() < self.quiet_until then return nil, "quiet" end
  self.last = copy(state)
  self.seq = self.seq + 1
  local snap = copy(state)
  snap.t = "snap"
  snap.origin = self.origin
  snap.epoch = self.epoch
  snap.seq = self.seq
  return snap
end

function M:remote(snap)
  if type(snap) ~= "table" or snap.origin == self.origin or type(snap.origin) ~= "string" then return nil end
  local seq, epoch = tonumber(snap.seq), snap.epoch
  if not seq then return nil end
  local peer = self.peers[snap.origin]
  if peer and peer.epoch == epoch and seq <= peer.seq then return nil end
  self.peers[snap.origin] = { epoch = epoch, seq = seq }
  local state = Snapshot.sanitize(snap, self.max_selected)
  if state == nil or state.module == nil then return nil end
  if self.last ~= nil and Snapshot.equal(state, self.last) then return nil end
  return state
end

-- The state the app really showed after it settled: it becomes the last synced state, but the quiet window that began
-- at `applied` is left as it was.
function M:record(state)
  self.last = copy(state)
end

function M:applied(state)
  self.last = copy(state)
  self.quiet_until = self.clock() + self.quiet
end

return M
