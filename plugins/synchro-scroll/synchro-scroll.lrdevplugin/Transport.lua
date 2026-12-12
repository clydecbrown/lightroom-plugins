-- The ways a line of JSON gets from LrC to the bridge helper and back. Each opens with the same shape:
--
--   local tr = Transport.open("socket" | "file" | "exec", { context =, log =, on_line =, ... })
--   tr.send(line)        -- LrC -> helper (line has no newline; the transport adds it)
--   tr.poll()            -- call from the poll loop; file transport reads new lines here
--   tr.close()
--   tr.describe          -- one line for the status text
--
-- socket: two LrSocket listeners on localhost; the helper connects to both (LrSocket can't connect out).
-- file:   append-only JSON-lines files in a spool directory, tailed by both sides.
-- exec:   one `bridge.py oneshot` process per snapshot (LrC -> Cf only; there is no way back).
local LrSocket = import "LrSocket"
local LrTasks = import "LrTasks"
local LrFileUtils = import "LrFileUtils"
local LrPathUtils = import "LrPathUtils"
local Lines = require "Lines"

local M = {}

M.SEND_PORT = 19491 -- the helper reads LrC's snapshots here
M.RECV_PORT = 19492 -- the helper writes its snapshots here

local function shell_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function open_socket(o)
  local framer = Lines.new()
  local tr = { describe = string.format("sockets %d (out) / %d (in)", M.SEND_PORT, M.RECV_PORT), connected = {} }
  local function cb(name)
    return {
      onConnecting = function(_, port) o.log("socket-connecting", { which = name, port = port }) end,
      onConnected = function(_, port)
        tr.connected[name] = true
        o.log("socket-connected", { which = name, port = port })
      end,
      onClosed = function()
        tr.connected[name] = false
        o.log("socket-closed", { which = name })
      end,
      onError = function(s, err)
        o.log("socket-error", { which = name, err = tostring(err) })
        if err == "timeout" then s:reconnect() end
      end,
    }
  end
  local out_cb, in_cb = cb("send"), cb("receive")
  tr.sender = LrSocket.bind {
    functionContext = o.context, plugin = _PLUGIN, port = M.SEND_PORT, mode = "send",
    onConnecting = out_cb.onConnecting, onConnected = out_cb.onConnected, onClosed = out_cb.onClosed,
    onError = out_cb.onError,
    onMessage = function(_, m) o.log("socket-unexpected-message", { bytes = #tostring(m) }) end,
  }
  tr.receiver = LrSocket.bind {
    functionContext = o.context, plugin = _PLUGIN, port = M.RECV_PORT, mode = "receive",
    onConnecting = in_cb.onConnecting, onConnected = in_cb.onConnected, onClosed = in_cb.onClosed,
    onError = in_cb.onError,
    onMessage = function(_, m)
      -- what onMessage hands over (whole line? a chunk?) is one of the things the probe records
      o.log("socket-chunk", { bytes = #tostring(m) })
      for _, line in ipairs(framer:feed(tostring(m))) do o.on_line(line) end
    end,
  }
  function tr.send(line) tr.sender:send(line .. "\n") end
  function tr.poll() end
  function tr.close()
    pcall(function() tr.sender:close() end)
    pcall(function() tr.receiver:close() end)
  end
  return tr
end

local function open_file(o)
  local dir = o.spool_dir
  LrFileUtils.createAllDirectories(dir)
  local out_path = LrPathUtils.child(dir, "lrc-to-cf.jsonl")
  local in_path = LrPathUtils.child(dir, "cf-to-lrc.jsonl")
  local framer = Lines.new()
  local offset = 0
  local f = io.open(in_path, "rb")
  if f then offset = f:seek("end"); f:close() end
  local tr = { describe = "files in " .. dir }
  function tr.send(line)
    local w, err = io.open(out_path, "ab")
    if not w then o.log("file-error", { err = tostring(err) }); return end
    w:write(line, "\n")
    w:close()
  end
  function tr.poll()
    local r = io.open(in_path, "rb")
    if not r then return end
    local size = r:seek("end")
    if size < offset then offset = 0 end
    if size > offset then
      r:seek("set", offset)
      local data = r:read(size - offset)
      offset = size
      for _, line in ipairs(framer:feed(data or "")) do o.on_line(line) end
    end
    r:close()
  end
  function tr.close() end
  return tr
end

local function open_exec(o)
  local tr = { describe = "one helper process per snapshot (LrC -> Cf only)" }
  function tr.send(line)
    local cmd = table.concat({
      shell_quote(o.python), "-I", shell_quote(o.bridge), "oneshot",
      "--cf-port", tostring(o.cf_port), "--token-file", shell_quote(o.token_file), "--index", shell_quote(o.index),
      shell_quote(line), ">/dev/null 2>&1",
    }, " ")
    local t0 = o.clock()
    LrTasks.startAsyncTask(function()
      local status = LrTasks.execute(cmd)
      o.log("exec-done", { status = status, ms = math.floor((o.clock() - t0) * 1000) })
    end)
  end
  function tr.poll() end
  function tr.close() end
  return tr
end

function M.open(kind, o)
  if kind == "socket" then return open_socket(o) end
  if kind == "file" then return open_file(o) end
  if kind == "exec" then return open_exec(o) end
  error("unknown transport " .. tostring(kind))
end

return M
