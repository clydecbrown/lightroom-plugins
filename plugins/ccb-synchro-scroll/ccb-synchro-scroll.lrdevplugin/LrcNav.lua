-- LrC's navigation state, read and applied through the SDK: module, selection, active photo, source, view. The
-- decisions about what to send and when are in Follower.lua and Sync.lua; this is only the SDK calls.
-- Call from inside an async task.
local LrApplication = import "LrApplication"
local LrApplicationView = import "LrApplicationView"
local LrDate = import "LrDate"
local LrTasks = import "LrTasks"
local Source = require "SourceKey"

local M = {}

local MAX_UUIDS = 300 -- a bigger selection is cut for the wire
local uuids = {}      -- localIdentifier -> uuid

local function uuid_of(photo)
  local id = photo.localIdentifier
  local u = uuids[id]
  if not u then
    u = photo:getRawMetadata("uuid")
    uuids[id] = u
  end
  return u
end

local function describe_source(catalog, s)
  if type(s) == "string" then
    if s == catalog.kAllPhotos then return { kind = "all", key = "all", name = "All Photographs" } end
    return { kind = s, key = s, name = s }
  end
  local ok, ty = pcall(function() return s:type() end)
  if not ok then return nil end
  if ty == "LrFolder" then
    return { kind = "folder", key = Source.folder_key(s:getPath()), name = s:getName() }
  elseif ty == "LrCollection" or ty == "LrPublishedCollection" then
    local key = Source.collection_key(catalog:getPath(), s.localIdentifier)
    return { kind = "collection", key = key, name = s:getName() }
  end
  return { kind = ty, key = tostring(s.localIdentifier), name = ty }
end

local function current_source(catalog)
  local sources = catalog:getActiveSources() or {}
  if sources[1] == nil then return nil end
  return describe_source(catalog, sources[1])
end

function M.read()
  local catalog = LrApplication.activeCatalog()
  local state = { module = LrApplicationView.getCurrentModuleName(), selected = {} }
  local active = catalog:getTargetPhoto()
  if active then
    state.active = uuid_of(active)
    local targets = catalog:getTargetPhotos() or {}
    for i, p in ipairs(targets) do
      if i > MAX_UUIDS then break end
      state.selected[#state.selected + 1] = uuid_of(p)
    end
    if #targets == 0 then state.selected[1] = state.active end
  end
  state.source = current_source(catalog)
  return state
end

local function apply_source(catalog, src)
  if Source.same(src, current_source(catalog)) then return "same" end
  if src.kind == "all" then
    catalog:setActiveSources(catalog.kAllPhotos)
    return "ok"
  elseif src.kind == "folder" then
    local folder = catalog:getFolderByPath(src.key)
    if not folder then return "folder not found" end
    catalog:setActiveSources({ folder })
    return "ok"
  elseif src.kind == "collection" then
    local id = Source.collection_id(src.key)
    local coll = id and catalog:getCollectionByLocalIdentifier(id)
    if not coll then return "collection not found" end
    catalog:setActiveSources({ coll })
    return "ok"
  end
  return "unsupported kind " .. tostring(src.kind)
end

-- Applies a snapshot: module, then source, then selection, then view. Returns as soon as the commands have run, as
-- { cmd_ms = ... }; the Follower reads the state LrC settles into a moment later.
function M.apply(state)
  local started = LrDate.currentTime()
  local catalog = LrApplication.activeCatalog()
  if state.module and state.module ~= LrApplicationView.getCurrentModuleName() then
    LrApplicationView.switchToModule(state.module)
    LrTasks.sleep(0.05)
  end
  local library = state.module == nil or state.module == "library"
  if state.source and Source.applies_in(state.module, state.source) then
    if apply_source(catalog, state.source) == "ok" then LrTasks.sleep(0.1) end
  end
  local photos = {}
  for _, u in ipairs(state.selected or {}) do
    local p = catalog:findPhotoByUuid(u)
    if p then
      photos[#photos + 1] = p
      uuids[p.localIdentifier] = u
    end
  end
  local active = state.active and catalog:findPhotoByUuid(state.active) or photos[1]
  if active then
    local others = {}
    for _, p in ipairs(photos) do
      if p ~= active then others[#others + 1] = p end
    end
    catalog:setSelectedPhotos(active, others)
  end
  if state.view and library then LrApplicationView.showView(state.view) end
  return { cmd_ms = math.floor((LrDate.currentTime() - started) * 1000 + 0.5) }
end

-- The uuid of every photo in the active catalog (for the check that Chromaforge has the same photos).
function M.uuids()
  local catalog = LrApplication.activeCatalog()
  local photos = catalog:getAllPhotos()
  local out = {}
  for _, meta in pairs(catalog:batchGetRawMetadata(photos, { "uuid" })) do
    if type(meta.uuid) == "string" then out[#out + 1] = meta.uuid end
  end
  return out
end

return M
