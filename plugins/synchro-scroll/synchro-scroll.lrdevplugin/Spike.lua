-- Menu item: T-002 spikes. Throwaway measurements for the "LrC plug-in manages everything" design; results go to
-- the SynchroScroll log (one `spike ...` line each). Reads an optional ~/Library/Caches/synchro-scroll/spike.json
-- ({"cfgDir": "<Chromaforge settings folder>", "cfPort": 19481}); the token is read from control-token-<port> there.
local LrApplication = import "LrApplication"
local LrApplicationView = import "LrApplicationView"
local LrBinding = import "LrBinding"
local LrDate = import "LrDate"
local LrDialogs = import "LrDialogs"
local LrFileUtils = import "LrFileUtils"
local LrFunctionContext = import "LrFunctionContext"
local LrHttp = import "LrHttp"
local LrLogger = import "LrLogger"
local LrPathUtils = import "LrPathUtils"
local LrSocket = import "LrSocket"
local LrTasks = import "LrTasks"
local LrView = import "LrView"
local Json = require "Json"
local State = require "State"

local logger = LrLogger("SynchroScroll")
logger:enable("logfile")
local function say(what, t)
  local parts = {}
  for k, v in pairs(t or {}) do parts[#parts + 1] = k .. "=" .. tostring(v) end
  table.sort(parts)
  logger:info(string.format("%.4f spike %s %s", LrDate.currentTime(), what, table.concat(parts, " ")))
end

local SEND_PORT, RECV_PORT = 19491, 19492
local function quote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

local function read_file(p)
  local f = io.open(p, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function config()
  local home = LrPathUtils.getStandardFilePath("home")
  local text = read_file(LrPathUtils.child(home, "Library/Caches/synchro-scroll/spike.json"))
  local c = text and Json.decode(text) or {}
  c.cfgDir = c.cfgDir or LrPathUtils.child(home, "Library/Application Support/Chromaforge")
  c.cfPort = tonumber(c.cfPort) or 19481
  return c
end

-- S4: can Lua see the token files, and can LrHttp tell a live control port from a dead one?
local function spike_discovery(c)
  local found = {}
  local ok, err = pcall(function()
    for p in LrFileUtils.files(c.cfgDir) do
      local name = LrPathUtils.leafName(p)
      if name:match("^control%-token%-%d+$") then found[#found + 1] = name end
    end
  end)
  say("S4-list", { dir = c.cfgDir, ok = ok, err = err, found = table.concat(found, ",") })
  for _, port in ipairs { c.cfPort, 19999 } do
    local t0 = LrDate.currentTime()
    local body, hdrs = LrHttp.get("http://127.0.0.1:" .. port .. "/", nil, 3)
    local ms = math.floor((LrDate.currentTime() - t0) * 1000)
    local h = hdrs or {}
    say("S4-http", {
      port = port, ms = ms, status = h.status, error = h.error and (h.error.name or h.error.errorCode) or "none",
      bytes = body and #body or 0,
    })
  end
end

-- Relay + sockets: S2 (big lines), S6 (several lines per write), S5 (what is left behind).
local function spike_relay(c, context, stopped)
  local token = (read_file(LrPathUtils.child(c.cfgDir, "control-token-" .. c.cfPort)) or ""):gsub("%s+", "")
  if token == "" then say("S2-abort", { reason = "no token file" }) return end
  local conn, pending, nid = {}, {}, 0
  local function cb(name)
    return {
      onConnected = function() conn[name] = true; say("socket-connected", { which = name }) end,
      onClosed = function() conn[name] = false; say("socket-closed", { which = name }) end,
      onError = function(s, err)
        say("socket-error", { which = name, err = err })
        if err == "timeout" then s:reconnect() end
      end,
    }
  end
  local a, b = cb("send"), cb("receive")
  local sender = LrSocket.bind {
    functionContext = context, plugin = _PLUGIN, port = SEND_PORT, mode = "send",
    onConnected = a.onConnected, onClosed = a.onClosed, onError = a.onError, onMessage = function() end,
  }
  local receiver = LrSocket.bind {
    functionContext = context, plugin = _PLUGIN, port = RECV_PORT, mode = "receive",
    onConnected = b.onConnected, onClosed = b.onClosed, onError = b.onError,
    onMessage = function(_, m)
      local t1 = LrDate.currentTime()
      local d0 = LrDate.currentTime()
      local obj = Json.decode(m)
      local dec = LrDate.currentTime() - d0
      local id = type(obj) == "table" and obj.id
      local p = id and pending[id]
      if p then
        pending[id] = nil
        p.bytes, p.rtt, p.dec, p.ok = #m, t1 - p.t0, dec, obj.ok
        p.done = true
      else
        say("S2-unmatched", { bytes = #m })
      end
    end,
  }
  -- helper process: the task blocks in execute until relay.sh exits, so it is also the supervisor
  local relay = LrPathUtils.child(_PLUGIN.path, "relay.sh")
  local relay_runs = 0
  LrTasks.startAsyncTask(function()
    while not stopped() do
      relay_runs = relay_runs + 1
      local t0 = LrDate.currentTime()
      local rc = LrTasks.execute(string.format("/bin/bash %s %d %d %d", quote(relay), SEND_PORT, RECV_PORT, c.cfPort))
      say("relay-exit", { rc = rc, secs = string.format("%.2f", LrDate.currentTime() - t0), run = relay_runs })
      if stopped() then break end
      LrTasks.sleep(1)
    end
  end)

  local function request(method, params, line_only)
    nid = nid + 1
    local p = { t0 = LrDate.currentTime() }
    pending[nid] = p
    local line = Json.encode({ id = nid, method = method, params = params or {} })
    if line_only then return line, p end
    sender:send(line .. "\n")
    return p
  end
  local function wait(p, secs)
    local t0 = LrDate.currentTime()
    while not p.done and LrDate.currentTime() - t0 < secs and not stopped() do LrTasks.sleep(0.005) end
    return p.done
  end

  local t0 = LrDate.currentTime()
  while not (conn.send and conn.receive) and LrDate.currentTime() - t0 < 20 and not stopped() do LrTasks.sleep(0.1) end
  say("S2-connected", {
    send = conn.send, receive = conn.receive, secs = string.format("%.1f", LrDate.currentTime() - t0),
  })
  if not (conn.send and conn.receive) then return end

  local p = request("auth", { token = token })
  say("S2-auth", { done = wait(p, 3), ok = p.ok, rtt_ms = p.rtt and math.floor(p.rtt * 1000) })

  -- S2: ui.inspect (large reply) and library.state (small) at 10 Hz
  for _, spec in ipairs {
    { "ui.inspect", {} },
    { "engine.execute", { command = "library.state", params = {} } },
  } do
    local n, ok, lost, sum, max, dsum, bytes = 30, 0, 0, 0, 0, 0, 0
    for _ = 1, n do
      local r = request(spec[1], spec[2])
      if wait(r, 3) then
        ok = ok + 1
        sum, dsum, bytes = sum + r.rtt, dsum + r.dec, r.bytes
        if r.rtt > max then max = r.rtt end
      else
        lost = lost + 1
      end
      LrTasks.sleep(0.1)
    end
    say("S2-" .. spec[1], {
      n = n, ok = ok, lost = lost, bytes = bytes, rtt_avg_ms = ok > 0 and math.floor(sum / ok * 1000) or -1,
      rtt_max_ms = math.floor(max * 1000), decode_avg_ms = ok > 0 and string.format("%.1f", dsum / ok * 1000) or -1,
    })
  end

  -- S6: three requests in one write
  local l1, p1 = request("engine.execute", { command = "library.state", params = {} }, true)
  local l2, p2 = request("engine.execute", { command = "library.state", params = {} }, true)
  local l3, p3 = request("engine.execute", { command = "library.state", params = {} }, true)
  sender:send(l1 .. "\n" .. l2 .. "\n" .. l3 .. "\n")
  wait(p1, 2); wait(p2, 2); wait(p3, 2)
  say("S6-multi", { p1 = p1.done, p2 = p2.done, p3 = p3.done })

  -- keep the link up until told to stop, with a request every 2 s to see it stay healthy
  while not stopped() do
    local r = request("engine.execute", { command = "library.state", params = {} })
    if not wait(r, 3) then say("hold-lost", {}) end
    LrTasks.sleep(2)
  end
  pcall(function() sender:close() end)
  pcall(function() receiver:close() end)
  say("sockets-closed", {})
end

-- S3: window-less polling against the dialog's observers: when does each notice a change?
local function signature(catalog)
  local sel = {}
  for _, p in ipairs(catalog:getTargetPhotos() or {}) do
    sel[#sel + 1] = p.localIdentifier
    if #sel >= 50 then break end
  end
  local src = {}
  for _, s in ipairs(catalog:getActiveSources() or {}) do
    local ok, name = pcall(function() return s:getName() end)
    src[#src + 1] = ok and name or "?"
  end
  local module = tostring(LrApplicationView.getCurrentModuleName())
  return table.concat(sel, ",") .. "|" .. table.concat(src, ",") .. "|" .. module
end

local function spike_poll(stopped)
  local catalog = LrApplication.activeCatalog()
  local last = signature(catalog)
  local n, sum, max, window_start = 0, 0, 0, LrDate.currentTime()
  while not stopped() do
    local t0 = LrDate.currentTime()
    local ok, sig = pcall(signature, catalog)
    local cost = LrDate.currentTime() - t0
    n, sum, max = n + 1, sum + cost, math.max(max, cost)
    if ok and sig ~= last then
      last = sig
      say("S3-poll-change", { sig = sig:sub(1, 60) })
    end
    if LrDate.currentTime() - window_start >= 10 then
      say("S3-poll-cost", {
        passes = n, avg_ms = string.format("%.2f", sum / n * 1000), max_ms = string.format("%.1f", max * 1000),
      })
      n, sum, max, window_start = 0, 0, 0, LrDate.currentTime()
    end
    LrTasks.sleep(0.1)
  end
end

LrTasks.startAsyncTask(function()
  if State.open then
    LrDialogs.message("Synchro Scroll", "A Synchro Scroll window is already open.", "info")
    return
  end
  State.open = true
  LrFunctionContext.callWithContext("synchro-scroll-spike", function(context)
    local f = LrView.osFactory()
    local props = LrBinding.makePropertyTable(context)
    props.status = "Spikes running. Results are in the SynchroScroll log. For S3: click and arrow through photos, "
      .. "change folder/collection and module for ~30 s, then close this window."
    local stop = false
    local function stopped() return stop end
    local c = config()
    LrTasks.startAsyncTask(function()
      say("start", { cfgDir = c.cfgDir, port = c.cfPort })
      local ok, err = LrTasks.pcall(spike_discovery, c)
      if not ok then say("S4-error", { err = err }) end
    end)
    LrTasks.startAsyncTask(function()
      local ok, err = LrTasks.pcall(spike_relay, c, context, stopped)
      if not ok then say("relay-error", { err = err }) end
    end)
    LrTasks.startAsyncTask(function()
      local ok, err = LrTasks.pcall(spike_poll, stopped)
      if not ok then say("poll-error", { err = err }) end
    end)
    LrDialogs.presentFloatingDialog(_PLUGIN, {
      title = "Synchro Scroll spikes (T-002)",
      contents = f:column { spacing = f:control_spacing(), width = 420,
        f:static_text { title = LrView.bind("status"), width = 420, height_in_lines = 5 },
        bind_to_object = props },
      blockTask = true,
      selectionChangeObserver = function() say("S3-observer", { what = "selection" }) end,
      sourceChangeObserver = function() say("S3-observer", { what = "source" }) end,
      windowWillClose = function() stop = true; say("window-closed", {}) end,
    })
    stop = true
  end)
  State.open = false
end, "synchro-scroll-spike")
