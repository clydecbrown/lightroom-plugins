-- Keys for the "source" part of a snapshot (what the grid is showing). Plain Lua 5.1, no SDK calls.
--   { kind = "all" }                                  all photographs
--   { kind = "folder", key = "/path/to/folder" }      a folder, path without a trailing slash
--   { kind = "collection", key = "<catalog path>:<local id>" }   the key Chromaforge's Lightroom import records
local M = {}

function M.folder_key(path)
  if type(path) ~= "string" then return nil end
  if #path > 1 then path = path:gsub("/+$", "") end
  return path
end

function M.collection_key(catalog_path, local_id)
  return tostring(catalog_path) .. ":" .. tostring(local_id)
end

function M.collection_id(key)
  if type(key) ~= "string" then return nil end
  return tonumber(key:match(":(%d+)$"))
end

-- Whether a source change can be applied while the app is in `module`: any source in Library (or an unknown module),
-- but only a collection elsewhere (seen live in Develop: collections follow; folders and All can't be set).
function M.applies_in(module, src)
  if module == nil or module == "library" then return true end
  return type(src) == "table" and src.kind == "collection"
end

-- True when two sources are the same place, or either is unknown (nil).
function M.same(a, b)
  if a == nil or b == nil then return true end
  if a.kind ~= b.kind then return false end
  if a.kind == "all" then return true end
  if a.kind == "folder" then return M.folder_key(a.key) == M.folder_key(b.key) end
  return a.key == b.key
end

return M
