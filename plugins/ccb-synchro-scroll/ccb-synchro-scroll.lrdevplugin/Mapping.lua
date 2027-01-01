-- LrC <-> Chromaforge identity, from the library's Interop/lightroom-index.json (written by Chromaforge's Lightroom
-- import). Photos are LrC uuids on the wire and Chromaforge ids on its side; collections are keyed
-- "<catalog path>:<local id>". Lua has no realpath, so the caller passes one (string -> string) that resolves
-- symlinks; paths are compared in resolved form because LrC reports real paths and Chromaforge keeps the imported ones.
-- Plain Lua 5.1.
local M = {}
M.__index = M

local function identity(p) return p end

function M.folder_key(path, realpath)
  if type(path) ~= "string" then return nil end
  if #path > 1 then path = path:gsub("/+$", "") end
  return (realpath or identity)(path)
end

function M.collection_key(key, realpath)
  if type(key) ~= "string" then return key end
  local path, ident = key:match("^(.*):(%d+)$")
  if not path then return key end
  return (realpath or identity)(path) .. ":" .. ident
end

-- How many of `uuids` (LrC photo ids) the index knows, and how many were given.
function M:overlap(uuids)
  local matched, total = 0, 0
  for _, u in ipairs(uuids or {}) do
    total = total + 1
    if self.to_cf[tostring(u):upper()] ~= nil then matched = matched + 1 end
  end
  return matched, total
end

function M.new(index, realpath)
  local self = setmetatable({
    realpath = realpath or identity, to_cf = {}, to_lrc = {}, album_of = {}, coll_of = {},
  }, M)
  if type(index) ~= "table" then return self end
  if type(index.photos) == "table" then
    for uuid, id in pairs(index.photos) do
      if type(uuid) == "string" and id ~= nil then
        self.to_cf[uuid:upper()] = id
        self.to_lrc[id] = uuid
      end
    end
  end
  if type(index.collections) == "table" then
    for key, id in pairs(index.collections) do
      local k = M.collection_key(key, self.realpath)
      self.album_of[k] = id
      -- LightCraft also records each collection as "lrcat:<catalog id>:<local id>", which LrC doesn't report
      if not (k:find("^lrcat:") and self.coll_of[id]) then self.coll_of[id] = k end
    end
  end
  return self
end

function M:cf_ids(uuids)
  local ids, missing = {}, {}
  for _, u in ipairs(uuids or {}) do
    local id = self.to_cf[tostring(u):upper()]
    if id ~= nil then ids[#ids + 1] = id else missing[#missing + 1] = u end
  end
  return ids, missing
end

function M:uuids(ids)
  local out, missing = {}, {}
  for _, id in ipairs(ids or {}) do
    local u = self.to_lrc[id]
    if u then out[#out + 1] = u else missing[#missing + 1] = id end
  end
  return out, missing
end

function M:album_for_key(key)
  return self.album_of[M.collection_key(key, self.realpath)]
end

return M
