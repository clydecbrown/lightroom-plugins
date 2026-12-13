-- The feature's settings, over an LrPrefs-style table (`LrPrefs.prefsForPlugin()`), with checked defaults so a stale or
-- hand-edited value can't break anything. Plain Lua 5.1.
local M = {}
M.__index = M

-- follow: Chromaforge -> LrC only; lead: LrC -> Chromaforge only
local DIRECTIONS = { both = true, follow = true, lead = true }

function M.new(store)
  return setmetatable({ store = store }, M)
end

function M:enabled() return self.store.follow_enabled == true end
function M:set_enabled(v) self.store.follow_enabled = v and true or false end

function M:direction()
  local d = self.store.follow_direction
  if DIRECTIONS[d] then return d end
  return "both"
end
function M:set_direction(d) self.store.follow_direction = DIRECTIONS[d] and d or "both" end

function M:last_port()
  local p = self.store.follow_last_port
  if type(p) == "number" and p > 0 and p < 65536 then return p end
  return nil
end
function M:set_last_port(p) self.store.follow_last_port = p end

return M
