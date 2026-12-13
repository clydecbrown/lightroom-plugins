-- Menu item: the Follow Chromaforge window. Shows what the feature does, its status and log, and lets you switch it on
-- or off and pick the direction. While it is open, LrC's selection and source observers wake the loop at once.
local LrBinding = import "LrBinding"
local LrDialogs = import "LrDialogs"
local LrFunctionContext = import "LrFunctionContext"
local LrPrefs = import "LrPrefs"
local LrTasks = import "LrTasks"
local LrView = import "LrView"
local Follow = require "Follow"
local Prefs = require "Prefs"

local HELP = "Keeps Lightroom Classic and Chromaforge on the same photos: selection, module, and folder or "
  .. "collection (loupe/grid goes from Chromaforge to LrC only). In Chromaforge, turn on the setting that lets "
  .. "other apps control it, and have it open a library imported from this catalog. The plug-in starts a small "
  .. "relay of its own and stops it when you switch off or quit. Closing this window leaves the feature running."

LrTasks.startAsyncTask(function()
  LrFunctionContext.callWithContext("synchro-follow-window", function(context)
    local f = LrView.osFactory()
    local prefs = Prefs.new(LrPrefs.prefsForPlugin())
    local props = LrBinding.makePropertyTable(context)
    props.on = Follow.state.running
    props.direction = prefs:direction()
    props.status, props.log = Follow.state.status, ""

    props:addObserver("on", function(_, _, v)
      prefs:set_enabled(v)
      if v then Follow.start(props.direction, prefs:last_port()) else Follow.stop() end
    end)
    props:addObserver("direction", function(_, _, v)
      prefs:set_direction(v)
      Follow.set_direction(v)
    end)

    local open = true
    LrTasks.startAsyncTask(function()
      while open do
        local st = Follow.state
        local s = st.stats or {}
        props.status = string.format("%s\nto Chromaforge %d, to LrC %d, mismatches %d, unmapped photos %d",
          tostring(st.status), s.to_cf or 0, s.to_lrc or 0, s.mismatches or 0, s.unmapped or 0)
        props.log = table.concat(st.lines, "\n")
        LrTasks.sleep(0.5)
      end
    end)

    LrDialogs.presentFloatingDialog(_PLUGIN, {
      title = "Follow Chromaforge",
      contents = f:column {
        bind_to_object = props, spacing = f:control_spacing(), fill_horizontal = 1,
        f:static_text { title = HELP, width = 460, height_in_lines = 5 },
        f:row {
          f:checkbox { title = "Follow Chromaforge", value = LrView.bind("on") },
          f:popup_menu {
            value = LrView.bind("direction"),
            items = {
              { title = "Both ways", value = "both" },
              { title = "Chromaforge leads LrC", value = "follow" },
              { title = "LrC leads Chromaforge", value = "lead" },
            },
          },
        },
        f:static_text { title = LrView.bind("status"), width = 460, height_in_lines = 2 },
        f:edit_field { value = LrView.bind("log"), width = 460, height_in_lines = 12, enabled = false },
      },
      blockTask = true,
      selectionChangeObserver = function() Follow.nudge() end,
      sourceChangeObserver = function() Follow.nudge() end,
      windowWillClose = function() open = false end,
    })
    open = false
  end)
end, "synchro-follow-window")
