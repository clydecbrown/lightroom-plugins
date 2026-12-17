-- The words the user reads about this plug-in, shared by the Synch window and the Plug-in Manager panel. Plain Lua 5.1.
local M = {}

M.DOCS = "https://github.com/clydecbrown/lightroom-plugins/tree/main/plugins/ccb-synchro-scroll"

M.SUMMARY = "Synchronize basic navigation across two copies of the image catalog. Compare the user interface and "
  .. "before & after develop settings."

M.STEPS = {
  "Quit Lightroom",
  "Open Chromaforge, and import this catalog",
  "Open Lightroom again",
  "In Chromaforge, open Settings \226\150\184 Connections \226\150\184 External Control, and check "
    .. "\"Allow other apps to take control\"",
  "Check the \"Synch\" option below",
  "When you are done, uncheck the synch control in both apps",
}

function M.help()
  local lines = { M.SUMMARY, "" }
  for _, step in ipairs(M.STEPS) do lines[#lines + 1] = "\226\128\162 " .. step end
  return table.concat(lines, "\n")
end

return M
