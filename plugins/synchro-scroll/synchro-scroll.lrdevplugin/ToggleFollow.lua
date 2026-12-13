-- Menu item: switch "Follow Chromaforge" on or off. The setting is remembered and resumes when LrC starts.
local LrDialogs = import "LrDialogs"
local LrPrefs = import "LrPrefs"
local LrTasks = import "LrTasks"
local Follow = require "Follow"
local Prefs = require "Prefs"

LrTasks.startAsyncTask(function()
  local prefs = Prefs.new(LrPrefs.prefsForPlugin())
  if Follow.state.running then
    prefs:set_enabled(false)
    Follow.stop()
    LrDialogs.showBezel("Follow Chromaforge: off")
  else
    prefs:set_enabled(true)
    Follow.start(prefs:direction(), prefs:last_port())
    LrDialogs.showBezel("Follow Chromaforge: on")
  end
end, "synchro-follow-toggle")
