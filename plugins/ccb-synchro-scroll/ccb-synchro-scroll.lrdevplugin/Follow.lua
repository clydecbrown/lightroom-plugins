-- Runtime of the Synch window's feature: the LrC side that needs no helper from the user. It owns LrC's two socket
-- listeners, keeps `relay.sh` running (which joins them to Chromaforge's control port with nc and ends by itself
-- when LrC or the other app goes away), finds Chromaforge from its control-token files (or LightCraft on its control
-- port), and runs the Follower loop.
-- All SDK calls and timing live here; the decisions are in the tested modules.
local LrDate = import "LrDate"
local LrFileUtils = import "LrFileUtils"
local LrFunctionContext = import "LrFunctionContext"
local LrHttp = import "LrHttp"
local LrLogger = import "LrLogger"
local LrPathUtils = import "LrPathUtils"
local LrSocket = import "LrSocket"
local LrTasks = import "LrTasks"
local CfClient = require "CfClient"
local Discover = require "Discover"
local Follower = require "Follower"
local Handshake = require "Handshake"
local Json = require "Json"
local Lines = require "Lines"
local Messages = require "Messages"
local LrcNav = require "LrcNav"
local RealPath = require "RealPath"
local Relay = require "Relay"
local Wake = require "Wake"

local M = {}

-- LrC's two listeners: our requests go out on SEND (relay.sh reads them), Chromaforge's replies come in on RECV
local SEND_PORT, RECV_PORT = 19491, 19492
local TICK = 0.1
local LIGHTCRAFT_PORT = 7980 -- the port in LightCraft's `--control` documentation
local LOG_LINES = 40
local MESSAGES = 10 -- what the window lists
local READS = { ["library.state"] = true, ["library.info"] = true, ["library.folders"] = true }

local logger = LrLogger("SynchroScroll")
logger:enable("logfile")

local S = {
  running = false, status = "off", lines = {}, messages = Messages.new(MESSAGES), direction = "both", stats = {},
}
M.state = S

local function now() return LrDate.currentTime() + 978307200 end

local function log(ev, fields)
  local parts = {}
  for k, v in pairs(fields or {}) do parts[#parts + 1] = k .. "=" .. tostring(v) end
  table.sort(parts)
  local line = string.format("%.4f follow %s %s", now(), ev, table.concat(parts, " "))
  logger:info(line)
  S.lines[#S.lines + 1] = os.date("%H:%M:%S ") .. ev .. " " .. table.concat(parts, " ")
  while #S.lines > LOG_LINES do table.remove(S.lines, 1) end
  if S.running and not S.stop then S.messages:event(ev, fields, os.date("%H:%M:%S")) end
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

-- development override: ~/Library/Caches/synchro-scroll/follow.json {"cfgDir": "...", "lightcraftPort": 7981}
local function override()
  local home = LrPathUtils.getStandardFilePath("home")
  local text = read_file(LrPathUtils.child(home, "Library/Caches/synchro-scroll/follow.json"))
  local c = text and Json.decode(text)
  return type(c) == "table" and c or {}
end

local function lightcraft_port()
  local p = override().lightcraftPort
  if type(p) == "number" and p > 0 and p < 65536 and p % 1 == 0 then return p end
  return LIGHTCRAFT_PORT
end

local function config_dirs()
  local dirs = {}
  local home = LrPathUtils.getStandardFilePath("home")
  local c = override()
  if type(c.cfgDir) == "string" then dirs[#dirs + 1] = c.cfgDir end
  local ok, env = pcall(os.getenv, "CHROMAFORGE_CONFIG_DIR")
  if ok and type(env) == "string" and env ~= "" then dirs[#dirs + 1] = env end
  dirs[#dirs + 1] = LrPathUtils.child(home, "Library/Application Support/Chromaforge")
  return dirs
end

local function list_dir(dir)
  local names = {}
  pcall(function()
    for p in LrFileUtils.files(dir) do names[#names + 1] = LrPathUtils.leafName(p) end
  end)
  return names
end

local function probe(port)
  local _, headers = LrHttp.get("http://127.0.0.1:" .. port .. "/", nil, 2)
  return Discover.alive_from_http(headers) and "alive" or "dead"
end

local function set_status(text)
  if S.status ~= text then
    S.status = text
    log("status", { text = text })
  end
end

-- Starts the feature (once). `direction` is "both", "follow" or "lead".
function M.start(direction, last_port)
  if S.running then return end
  S.running, S.direction, S.stop = true, direction or "both", false
  S.stats = {}
  S.messages:clear()
  LrTasks.startAsyncTask(function()
    local ok, err = LrTasks.pcall(function()
      LrFunctionContext.callWithContext("synchro-follow", function(context) M.run(context, last_port) end)
    end)
    if not ok then log("crashed", { err = tostring(err) }) end
    S.running = false
    set_status("off")
  end, "synchro-follow")
end

function M.stop()
  S.stop = true
  S.messages:clear()
end

function M.set_direction(d)
  S.direction = d
  if S.follower then S.follower.direction = d end
end

local wake = Wake.new(LrDate.currentTime)

function M.nudge() wake:nudge() end

function M.run(context, last_port)
  local conn, opened, trusted = { send = false, receive = false }, false, false
  local client
  local sender, receiver
  -- the relay proves itself with this token (see Handshake.lua); nothing is sent to the listeners before that
  local link_token = Handshake.new_token(function(n)
    local f = io.open("/dev/urandom", "rb")
    if not f then return nil end
    local bytes = f:read(n)
    f:close()
    return bytes
  end)
  if not link_token then
    S.cf_problem = "cannot make a secure token"
    log("no-token", {})
    return
  end
  local rejected = 0

  local function try_open()
    if conn.send and conn.receive and trusted and not opened then
      opened = true
      log("link-up", {})
      client:on_open()
    end
  end

  client = CfClient.new {
    token = "", clock = LrDate.currentTime, timeout = 3,
    send = function(line) if sender then sender:send(line .. "\n") end end,
    on_state = function(st)
      log("cf-client", { state = st })
      if st == "ready" then log("connected", { app = client.app }) end
    end,
    reconnect = function() end,
  }

  -- A listener is finished once its connection closes (SDK: onClosed), and reconnect() is only for timeouts, so
  -- when the link goes down both sockets are closed and a fresh pair is bound for the next relay.
  local gen, reopening, open_sockets = 0, false, nil
  local function reopen(delay)
    if reopening or S.stop then return end
    reopening = true
    gen = gen + 1 -- callbacks of the old sockets stop counting
    LrTasks.startAsyncTask(function()
      for _, sock in ipairs { sender, receiver } do LrTasks.pcall(function() sock:close() end) end
      LrTasks.sleep(delay)
      reopening = false
      if not S.stop then open_sockets() end
    end)
  end

  local function callbacks(name, mine)
    return {
      onConnected = function()
        if mine ~= gen then return end
        conn[name] = true
        try_open()
      end,
      onClosed = function()
        if mine ~= gen then return end
        conn[name], trusted = false, false
        if opened then
          opened = false
          client:on_closed()
          S.reset = true
          log("link-down", { which = name })
        end
        reopen(0.5)
      end,
      onError = function(s, err)
        if mine ~= gen then return end
        if err == "timeout" then
          s:reconnect()
        else
          log("socket-error", { which = name, err = tostring(err) })
          reopen(2)
        end
      end,
    }
  end

  function open_sockets()
    local my = gen
    conn.send, conn.receive, trusted = false, false, false
    local a, b = callbacks("send", my), callbacks("receive", my)
    sender = LrSocket.bind {
      functionContext = context, plugin = _PLUGIN, port = SEND_PORT, mode = "send",
      onConnected = a.onConnected, onClosed = a.onClosed, onError = a.onError, onMessage = function() end,
    }
    receiver = LrSocket.bind {
      functionContext = context, plugin = _PLUGIN, port = RECV_PORT, mode = "receive",
      onConnected = b.onConnected, onClosed = b.onClosed, onError = b.onError,
      onMessage = function(_, m)
        if my ~= gen then return end
        for _, line in ipairs(Lines.messages(tostring(m))) do
          if trusted then
            client:on_line(line)
          elseif Handshake.accepts(link_token, line) then
            trusted = true
            log("link-trusted", {})
            try_open()
          else
            rejected = rejected + 1
            if rejected <= 3 then log("link-rejected", { bytes = #line }) end
          end
        end
      end,
    }
    log("sockets-open", { gen = my })
  end
  open_sockets()

  -- keep the relay alive; it connects the two listeners to whichever Chromaforge answers
  local found
  local script = LrPathUtils.child(_PLUGIN.path, "relay.sh")
  LrTasks.startAsyncTask(function()
    Relay.supervise {
      command = "relay",
      clock = LrDate.currentTime, sleep = LrTasks.sleep, stopped = function() return S.stop end,
      log = function(ev, f) log(ev, f) end,
      run = function()
        found = Discover.find {
          dirs = config_dirs(), list = list_dir, read = read_file, probe = probe, prefer = last_port,
          fallback_port = lightcraft_port(),
        }
        if not found then
          S.cf_problem = "Waiting for Chromaforge (external control on) or LightCraft (started with --control)"
          log("cf-not-found", {})
          return 1
        end
        S.cf_problem = nil
        client.token = found.token
        log("cf-found", { port = found.port, stale = found.stale, others = found.others })
        return LrTasks.execute(Relay.command(script, SEND_PORT, RECV_PORT, found.port, link_token))
      end,
    }
  end)

  -- blocking calls to Chromaforge for the Follower: wait in this task, so nothing here blocks LrC
  local function await(method, params, safe)
    local done, res, err = false, nil, nil
    client:call(method, params, function(r, e) done, res, err = true, r, e end, { safe = safe })
    while not done and not S.stop do
      client:tick()
      LrTasks.sleep(0.003)
    end
    return res, err
  end
  local cf = {
    execute = function(command, params)
      return await("engine.execute", { command = command, params = params or {} }, READS[command] == true)
    end,
    call = function(method, params) return await(method, params or {}, true) end,
  }
  local real = RealPath.new(RealPath.batch_via(LrTasks.execute,
    LrPathUtils.child(LrPathUtils.getStandardFilePath("temp"), "synchro-scroll-realpath.txt"), read_file))
  local function make_follower()
    return Follower.new {
      lrc = {
        read = LrcNav.read, apply = LrcNav.apply, uuids = LrcNav.uuids,
      }, cf = cf, real = real, direction = S.direction,
      clock = LrDate.currentTime, log = log, epoch = math.floor(now()),
      load_index = function(path)
        local text = read_file(path)
        if not text then return nil, "cannot read " .. path end
        local idx = Json.decode(text)
        if type(idx) ~= "table" then return nil, "unreadable index" end
        return idx
      end,
    }
  end
  S.follower = make_follower()

  local last_status
  while not S.stop do
    local why = wake:wait(LrTasks.sleep, TICK, function() return S.stop end)
    local ok, err = LrTasks.pcall(function()
      client:tick()
      if S.reset then
        S.reset = false
        S.follower:reset()
      end
      local f = S.follower
      f.direction = S.direction
      if client.state == "ready" then
        f.app = client.app
        f:tick(why)
        set_status(f.ready and ("Following " .. client.app .. " (" .. S.direction .. ")")
          or ("Connected, but: " .. tostring(f.problem or "loading")))
      elseif client.state == "refused" then
        set_status("Chromaforge refused the control token")
      else
        set_status(S.cf_problem or "Connecting")
      end
      S.stats = f.stats
    end)
    if not ok and err ~= last_status then
      last_status = err
      log("tick-error", { err = tostring(err) })
    end
  end
  pcall(function() sender:close() end)
  pcall(function() receiver:close() end)
  client:fail_all("stopped")
  log("stopped", {})
end

return M
