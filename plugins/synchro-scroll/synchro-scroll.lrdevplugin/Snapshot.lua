-- A navigation snapshot: the part of LrC's (or Chromaforge's) state that the two apps keep in step.
--
--   { module = "library"|"develop"|..., view = "grid"|"loupe"|nil, active = <uuid>|nil, selected = { <uuid>, ... },
--     source = { kind = "all"|"folder"|"collection"|..., key = <string>, name = <string> }|nil }
--
-- Photos are LrC `uuid`s on the wire. `view` is nil when the sender can't tell (LrC has no view getter). Plain Lua 5.1.
local M = {}

local MODULES = { library = true, develop = true, map = true, book = true, slideshow = true, print = true, web = true }
M.MODULES = MODULES

local function set_key(list)
  local copy = {}
  for i, v in ipairs(list or {}) do copy[i] = tostring(v) end
  table.sort(copy)
  return table.concat(copy, "\n")
end

local function source_key(s)
  if type(s) ~= "table" then return nil end
  return tostring(s.kind) .. "|" .. tostring(s.key)
end

-- True when two snapshots describe the same navigation state. A nil `view` or `source` on either side means "can't
-- tell", not "different". Selection order doesn't matter.
function M.equal(a, b)
  if a == nil or b == nil then return a == b end
  if a.module ~= b.module then return false end
  if a.active ~= b.active then return false end
  if set_key(a.selected) ~= set_key(b.selected) then return false end
  if a.view ~= nil and b.view ~= nil and a.view ~= b.view then return false end
  local sa, sb = source_key(a.source), source_key(b.source)
  if sa ~= nil and sb ~= nil and sa ~= sb then return false end
  return true
end

-- Names of the fields that differ, for the log and the status line.
function M.changes(old, new)
  local out = {}
  if old == nil then return { "all" } end
  if old.module ~= new.module then out[#out + 1] = "module" end
  if old.view ~= new.view and old.view ~= nil and new.view ~= nil then out[#out + 1] = "view" end
  if old.active ~= new.active then out[#out + 1] = "active" end
  if set_key(old.selected) ~= set_key(new.selected) then out[#out + 1] = "selected" end
  local so, sn = source_key(old.source), source_key(new.source)
  if so ~= nil and sn ~= nil and so ~= sn then out[#out + 1] = "source" end
  return out
end

-- Rebuilds a snapshot from untrusted input (a decoded line from the other app): known fields only, right types,
-- at most `max_selected` photos. Returns nil when it isn't a table.
function M.sanitize(raw, max_selected)
  if type(raw) ~= "table" then return nil end
  local s = { selected = {} }
  if type(raw.module) == "string" and MODULES[raw.module] then s.module = raw.module end
  local views = { grid = true, loupe = true, compare = true, survey = true }
  if views[raw.view] then s.view = raw.view end
  if type(raw.active) == "string" then s.active = raw.active end
  if type(raw.selected) == "table" then
    for _, v in ipairs(raw.selected) do
      if type(v) == "string" and #s.selected < (max_selected or 5000) then s.selected[#s.selected + 1] = v end
    end
  end
  if type(raw.source) == "table" and type(raw.source.kind) == "string" then
    s.source = { kind = raw.source.kind, key = tostring(raw.source.key or ""), name = tostring(raw.source.name or "") }
  end
  return s
end

return M
