-- Applies a snapshot to Chromaforge through a CfClient-like `client:execute(command, params, cb)`; plain Lua 5.1.
-- Order matters: module, then source (before selecting: Chromaforge drops back to All Photos if asked to select a
-- photo outside the current folder), then selection, then view. A failed step is recorded and the next still runs.
--
--   CfApply.run(client, mapping, state, { realpath = fn, current = snapshot-or-nil }, function(result) end)
--
-- `current` is the last state read from Chromaforge: a module or source that already matches is not sent again.
-- `result` has one entry per step ("ok", "same", or the reason) plus `unmapped` (photos not in the index).
local Mapping = require "Mapping"
local LcView = require "LcView"
local Source = require "SourceKey"

local M = {}

local WIRE_VIEW_TO_CF = {
  loupe = "view.detail", grid = "view.squareGrid", compare = "view.compare", survey = "view.survey",
}

local function outcome(res, err)
  if res ~= nil then return "ok" end
  return tostring(err or "error")
end

local function find_folder(nodes, want, realpath)
  local stack = {}
  for _, n in ipairs(type(nodes) == "table" and nodes or {}) do stack[#stack + 1] = n end
  while #stack > 0 do
    local n = table.remove(stack)
    if type(n) == "table" then
      if n.selectable and Mapping.folder_key(n.path, realpath) == want then return n.path end
      for _, c in ipairs(type(n.children) == "table" and n.children or {}) do stack[#stack + 1] = c end
    end
  end
  return nil
end

local function same_source(a, b)
  return type(a) == "table" and type(b) == "table" and a.kind == b.kind and a.key == b.key
end

function M.run(client, mapping, state, opts, done)
  opts = opts or {}
  local realpath = opts.realpath
  local current = opts.current or {}
  local result = {}
  local steps = {}

  steps[#steps + 1] = function(nxt)
    if state.module and state.module ~= current.module and current.panel then
      -- LightCraft: the module is a view and a panel
      local params = LcView.params(state.module, current.panel)
      if not params then
        result.module = "unsupported"
        nxt()
      elseif next(params) == nil then
        nxt()
      else
        client:call("ui.set", params, function(r, e)
          result.module = outcome(r, e)
          nxt()
        end)
      end
    elseif state.module and state.module ~= current.module then
      client:execute("module.switch", { module = state.module }, function(r, e)
        result.module = outcome(r, e)
        nxt()
      end)
    else
      nxt()
    end
  end

  steps[#steps + 1] = function(nxt)
    local src = state.source
    if not src or not Source.applies_in(state.module, src) then return nxt() end
    if same_source(src, current.source) then
      result.source = "same"
      return nxt()
    end
    local function send(params)
      client:execute("library.source", params, function(r, e)
        result.source = outcome(r, e)
        nxt()
      end)
    end
    if src.kind == "all" then
      send({ kind = "all" })
    elseif src.kind == "collection" then
      local album = mapping:album_for_key(src.key)
      if album == nil then
        result.source = "collection not in index"
        nxt()
      else
        send({ kind = "album", id = album })
      end
    elseif src.kind == "folder" then
      client:execute("library.folders", {}, function(nodes)
        local path = nodes and find_folder(nodes, Mapping.folder_key(src.key, realpath), realpath)
        if path then
          send({ kind = "libraryFolder", path = path })
        else
          result.source = "folder not in library"
          nxt()
        end
      end)
    else
      result.source = "unsupported kind " .. tostring(src.kind)
      nxt()
    end
  end

  steps[#steps + 1] = function(nxt)
    local ids, missing = mapping:cf_ids(state.selected)
    if #missing > 0 then result.unmapped = #missing end
    if #ids == 0 then return nxt() end
    local active = state.active and mapping:cf_ids({ state.active })[1] or ids[1]
    client:execute("library.select", { ids = ids, active = active, mode = "replace" }, function(r, e)
      result.select = outcome(r, e)
      nxt()
    end)
  end

  steps[#steps + 1] = function(nxt)
    local command = WIRE_VIEW_TO_CF[state.view]
    if not command or (state.module or "library") ~= "library" then return nxt() end
    client:execute(command, {}, function(r, e)
      result.view = outcome(r, e)
      nxt()
    end)
  end

  local i = 0
  local function nxt()
    i = i + 1
    if steps[i] then steps[i](nxt) else done(result) end
  end
  nxt()
end

return M
