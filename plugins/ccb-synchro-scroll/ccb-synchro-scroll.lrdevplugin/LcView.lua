-- LightCraft has no modules: one view, side panels and a map view. These are the two translations between that and
-- LrC's modules. Plain Lua 5.1.
local M = {}

-- panels that edit the photo; with one of them open on a single photo, LightCraft is doing what LrC's Develop does
local EDITING = {
  edit = true, profiles = true, crop = true, remove = true, masking = true, redEye = true, negative = true,
}
-- panels that both of LrC's modules have something like, so they don't say which one it is
local EITHER = { versions = true, activity = true }
local SINGLE = { detail = true, reference = true }

-- The LrC module for what LightCraft shows (`ui` from `ui.inspect`). `previous` is the module it was last read as.
function M.module(ui, previous)
  if ui.view == "map" then return "map" end
  if SINGLE[ui.view] then
    if EDITING[ui.right] then return "develop" end
    if EITHER[ui.right] and previous == "develop" then return "develop" end
  end
  return "library"
end

-- The `ui.set` params that show `module`, given what LightCraft shows now (`panel`: view, right, lastGrid); an empty
-- table when it already does, nil when LightCraft has nothing like the module.
function M.params(module, panel)
  local p = {}
  if module == "develop" then
    if SINGLE[panel.view] then
      if not EDITING[panel.right] then p.right = "edit" end
    else
      -- coming from a grid, a tool panel left open behind it shouldn't start its tool
      p.view, p.right = "detail", "edit"
    end
  elseif module == "library" then
    if panel.view == "map" then
      p.view = panel.lastGrid or "squareGrid"
    elseif SINGLE[panel.view] and EDITING[panel.right] then
      p.right = "none"
    end
  elseif module == "map" then
    if panel.view ~= "map" then p.view = "map" end
  else
    return nil
  end
  return p
end

return M
