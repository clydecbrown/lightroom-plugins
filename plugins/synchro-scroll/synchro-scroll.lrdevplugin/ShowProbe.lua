-- Menu item: opens the Synchro Scroll probe, a floating dialog that stays open while you work in LrC.
local LrApplication = import "LrApplication"
local LrBinding = import "LrBinding"
local LrDialogs = import "LrDialogs"
local LrFunctionContext = import "LrFunctionContext"
local LrPathUtils = import "LrPathUtils"
local LrPrefs = import "LrPrefs"
local LrTasks = import "LrTasks"
local LrView = import "LrView"
local Probe = require "Probe"
local State = require "State"

LrTasks.startAsyncTask(function()
  if State.open then
    LrDialogs.message("Synchro Scroll probe", "The probe window is already open.", "info")
    return
  end
  State.open = true
  LrFunctionContext.callWithContext("synchro-scroll", function(context)
    local f = LrView.osFactory()
    local prefs = LrPrefs.prefsForPlugin()
    local props = LrBinding.makePropertyTable(context)
    local home = LrPathUtils.getStandardFilePath("home")
    props.mode = prefs.mode or "observe"
    props.transport = prefs.transport or "socket"
    props.status = ""
    props.eventLog = ""
    props.cfPort = prefs.cfPort or "19481"
    props.tokenFile = prefs.tokenFile or ""
    props.index = prefs.index or ""
    props.spoolDir = prefs.spoolDir or LrPathUtils.child(LrPathUtils.child(home, "Library/Caches"), "synchro-scroll")

    local function cfg()
      return {
        python = "/usr/bin/python3", bridge = LrPathUtils.child(LrPathUtils.parent(_PLUGIN.path), "tools/bridge.py"),
        cf_port = tonumber(props.cfPort) or 19481, token_file = props.tokenFile, index = props.index,
        spool_dir = props.spoolDir,
      }
    end

    local probe = Probe.new { props = props, context = context, cfg = cfg() }
    local function reopen()
      probe.cfg = cfg()
      prefs.mode, prefs.transport, prefs.cfPort, prefs.tokenFile, prefs.index, prefs.spoolDir =
        props.mode, props.transport, props.cfPort, props.tokenFile, props.index, props.spoolDir
      probe:open_transport()
    end
    props:addObserver("mode", function() reopen() end)
    props:addObserver("transport", function() reopen() end)

    local instructions = table.concat({
      "Click photos and use the arrow keys, press e / g (loupe / grid) and d (Develop), switch Library/Develop,",
      "change the folder or collection, and type in the filter bar. Each change appears below with a timestamp",
      "(also in ~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SynchroScroll.log).",
      "Mode 'observe' only logs. The other modes need the bridge helper running (see the plug-in's README).",
      "Note e vs g: LrC reports no event for loupe/grid, so expect nothing from them.",
    }, "\n")

    local contents = f:column {
      bind_to_object = props, spacing = f:control_spacing(),
      f:static_text { title = instructions, width_in_chars = 80, height_in_lines = 5 },
      f:row {
        f:static_text { title = "Mode" },
        f:popup_menu { value = LrView.bind "mode", items = {
          { title = "Observe only", value = "observe" }, { title = "LrC -> Chromaforge", value = "send" },
          { title = "LrC <- Chromaforge", value = "receive" }, { title = "LrC <-> Chromaforge", value = "both" } } },
        f:static_text { title = "Transport" },
        f:popup_menu { value = LrView.bind "transport", items = {
          { title = "LrSocket + helper", value = "socket" }, { title = "Spool files + helper", value = "file" },
          { title = "Process per event (send only)", value = "exec" } } },
      },
      f:row {
        f:static_text { title = "Cf port" }, f:edit_field { value = LrView.bind "cfPort", width_in_chars = 6 },
        f:static_text { title = "Token file" }, f:edit_field { value = LrView.bind "tokenFile", width_in_chars = 28 },
      },
      f:row { f:static_text { title = "Spool dir" },
        f:edit_field { value = LrView.bind "spoolDir", width_in_chars = 50 } },
      f:row { f:static_text { title = "Index" }, f:edit_field { value = LrView.bind "index", width_in_chars = 50 },
        f:push_button { title = "Apply", action = function() reopen() end } },
      f:static_text { title = LrView.bind "status", width_in_chars = 80, height_in_lines = 4, font = "<system/small>" },
      f:static_text { title = LrView.bind "eventLog", width_in_chars = 80, height_in_lines = 14,
        font = "<system/small>" },
    }

    LrTasks.startAsyncTask(function()
      probe:open_transport()
      probe:log("probe-started", { lrc = LrApplication.versionString(), transport = props.transport,
        mode = props.mode })
      while not probe.stopped do
        local ok, err = LrTasks.pcall(function() probe:tick() end)
        if not ok then probe:log("tick-error", { err = tostring(err) }) end
        LrTasks.sleep(0.1)
      end
    end)

    LrDialogs.presentFloatingDialog(_PLUGIN, {
      title = "Synchro Scroll probe",
      contents = contents,
      blockTask = true,
      selectionChangeObserver = function() probe:on_selection_observer() end,
      sourceChangeObserver = function() probe:on_source_observer() end,
      windowWillClose = function() probe:stop() end,
    })
    probe:stop()
  end)
  State.open = false
end, "synchro-scroll-probe")
