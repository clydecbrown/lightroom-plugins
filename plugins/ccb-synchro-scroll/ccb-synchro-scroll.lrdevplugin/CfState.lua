-- Chromaforge's navigation state, as a snapshot (see Snapshot.lua), from the replies to `library.state` and
-- `ui.inspect`. Pure: the caller does the calls. Plain Lua 5.1.
local Snapshot = require "Snapshot"
local Mapping = require "Mapping"
local LcView = require "LcView"

local M = {}

local VIEW_TO_WIRE = {
  detail = "loupe", squareGrid = "grid", photoGrid = "grid", compare = "compare", survey = "survey",
}
M.VIEW_TO_WIRE = VIEW_TO_WIRE

-- Chromaforge's source as a wire source, or nil when LrC can't be told (a Chromaforge-only album, memories...).
function M.source(st, mapping, realpath)
  local src = type(st.source) == "table" and st.source or {}
  local label = tostring(st.sourceLabel or "")
  if src.kind == "all" then return { kind = "all", key = "all", name = label } end
  if src.kind == "album" and mapping.coll_of[src.id] then
    return { kind = "collection", key = mapping.coll_of[src.id], name = label }
  end
  if src.kind == "libraryFolder" and type(st.libraryFolder) == "string" then
    return { kind = "folder", key = Mapping.folder_key(st.libraryFolder, realpath), name = label }
  end
  return nil
end

-- LightCraft reports no module, so one is worked out from its view and panel (`previous`: the module read last time),
-- and `panel` keeps what is needed to change it.
function M.read(ls, ui, mapping, realpath, previous)
  if type(ls) ~= "table" or type(ui) ~= "table" then return nil end
  local u = type(ui.ui) == "table" and ui.ui or {}
  local sel = type(ls.selection) == "table" and ls.selection or {}
  local uuids, missing = mapping:uuids(sel.ids)
  local s = { selected = uuids, missing = #missing, active = mapping.to_lrc[sel.active] }
  local module = u.module
  if module == nil and type(u.view) == "string" then
    module = LcView.module(u, previous)
    s.panel = { view = u.view, right = u.right, lastGrid = u.lastGrid }
  end
  if Snapshot.MODULES[module] then s.module = module end
  if module == "library" and VIEW_TO_WIRE[u.view] then s.view = VIEW_TO_WIRE[u.view] end
  s.source = M.source(ls, mapping, realpath)
  return s
end

return M
