-- Menu item: the Synch with Chromaforge window. Shows how to set it up, lets you switch it on or off and pick the
-- direction, and lists what was sent and received. While it is open, LrC's selection and source observers wake the
-- loop at once; closing it leaves the feature running.
local LrBinding = import "LrBinding"
local LrDialogs = import "LrDialogs"
local LrFunctionContext = import "LrFunctionContext"
local LrHttp = import "LrHttp"
local LrPrefs = import "LrPrefs"
local LrTasks = import "LrTasks"
local LrView = import "LrView"
local Follow = require "Follow"
local Prefs = require "Prefs"

local DOCS = "https://github.com/clydecbrown/lightroom-plugins/tree/main/plugins/ccb-synchro-scroll"

local HELP = "Synchronize basic navigation across two copies of the image catalog. Compare the user interface and "
  .. "before & after develop settings.\n\n"
  .. "\226\128\162 Quit Lightroom\n"
  .. "\226\128\162 Open Chromaforge, and import this catalog\n"
  .. "\226\128\162 Open Lightroom again\n"
  .. "\226\128\162 In Chromaforge, open Settings \226\150\184 Connections \226\150\184 External Control, and check "
  .. "\"Allow other apps to take control\"\n"
  .. "\226\128\162 Check the \"Synch\" option below\n"
  .. "\226\128\162 When you are done, uncheck the synch control in both apps"

LrTasks.startAsyncTask(function()
  LrFunctionContext.callWithContext("synchro-follow-window", function(context)
    local f = LrView.osFactory()
    local prefs = Prefs.new(LrPrefs.prefsForPlugin())
    local props = LrBinding.makePropertyTable(context)
    props.on = Follow.state.running
    props.direction = prefs:direction()
    props.log = ""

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
        local text = Follow.state.running and table.concat(Follow.state.messages:lines(), "\n") or ""
        if text ~= props.log then props.log = text end
        LrTasks.sleep(0.5)
      end
    end)

    -- A floating dialog can't be resized (only modal dialogs can, and those block LrC), so it has a fixed size.
    -- Its position is remembered by `save_frame`.
    LrDialogs.presentFloatingDialog(_PLUGIN, {
      title = "Synch with Chromaforge",
      save_frame = "synchWindow",
      contents = f:column {
        bind_to_object = props, spacing = f:control_spacing(), fill_horizontal = 1,
        f:static_text { title = HELP, width = 480, height_in_lines = 10 },
        f:push_button { title = "Documentation", action = function() LrHttp.openUrlInBrowser(DOCS) end },
        f:row {
          f:checkbox { title = "Synch", value = LrView.bind("on") },
          f:popup_menu {
            value = LrView.bind("direction"),
            items = {
              { title = "Both directions", value = "both" },
              { title = "Lightroom leads Chromaforge", value = "lead" },
              { title = "Chromaforge leads Lightroom", value = "follow" },
            },
          },
        },
        f:edit_field { value = LrView.bind("log"), width = 480, height_in_lines = 10, enabled = false },
      },
      blockTask = true,
      selectionChangeObserver = function() Follow.nudge() end,
      sourceChangeObserver = function() Follow.nudge() end,
      windowWillClose = function() open = false end,
    })
    open = false
  end)
end, "synchro-follow-window")
