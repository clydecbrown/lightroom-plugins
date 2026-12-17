-- Menu item: the Synch with Chromaforge window. Shows how to set it up, lets you switch it on or off and pick the
-- direction, and lists what was sent and received. While it is open, LrC's selection and source observers wake the
-- loop at once; closing it leaves the feature running.
local LrBinding = import "LrBinding"
local LrColor = import "LrColor"
local LrDialogs = import "LrDialogs"
local LrFunctionContext = import "LrFunctionContext"
local LrHttp = import "LrHttp"
local LrPrefs = import "LrPrefs"
local LrTasks = import "LrTasks"
local LrView = import "LrView"
local Follow = require "Follow"
local Prefs = require "Prefs"

local ROWS = 10 -- the log: this many fixed rows, oldest at the top, newest at the bottom
local COLORS = {
  send = LrColor(0.25, 0.45, 0.85), receive = LrColor(0.2, 0.6, 0.3), info = LrColor(0.5, 0.5, 0.5),
  warn = LrColor(0.85, 0.5, 0.1), problem = LrColor(0.85, 0.2, 0.2),
}
local PLAIN = LrColor(0.5, 0.5, 0.5)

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
    for i = 1, ROWS do props["t" .. i], props["c" .. i] = "", PLAIN end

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
        local rows = Follow.state.running and Follow.state.messages:rows() or {}
        local first = ROWS - #rows -- blank rows go at the top
        for i = 1, ROWS do
          local row = rows[i - first]
          local text = row and row.text or ""
          if props["t" .. i] ~= text then
            props["t" .. i], props["c" .. i] = text, row and COLORS[row.kind] or PLAIN
          end
        end
        LrTasks.sleep(0.5)
      end
    end)

    local log = { spacing = 2 }
    for i = 1, ROWS do
      log[#log + 1] = f:static_text {
        title = LrView.bind("t" .. i), text_color = LrView.bind("c" .. i), width = 480, font = "<system/small>",
      }
    end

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
        f:column(log),
      },
      blockTask = true,
      selectionChangeObserver = function() Follow.nudge() end,
      sourceChangeObserver = function() Follow.nudge() end,
      windowWillClose = function() open = false end,
    })
    open = false
  end)
end, "synchro-follow-window")
