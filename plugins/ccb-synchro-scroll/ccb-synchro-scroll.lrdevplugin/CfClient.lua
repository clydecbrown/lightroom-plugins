-- Chromaforge control protocol, client side, as a plain state machine (no sockets, no LrC calls): the shell feeds it
-- what the transport does and it says what to send. Plain Lua 5.1.
--
--   local c = CfClient.new { token = ..., send = function(line) end, clock = os.clock, timeout = 3,
--                            reconnect = function() end, on_state = function(state) end }
--   c:on_open()            the connection to Chromaforge is up: authenticate, then run queued calls
--   c:on_closed()          the connection is gone
--   c:on_line(line)        one reply line from Chromaforge
--   c:tick()               call every ~100 ms: expires requests that got no reply
--   c:call(method, params, cb, opts)   cb(result) or cb(nil, errorText); opts.safe = true if resending can't hurt
--   c:execute(command, params, cb, opts)   an `engine.execute` call
--   c:fail_all(text)       fail everything waiting (used when the feature is switched off)
--
-- One request is in flight at a time. State is "down", "authing", "ready" or "refused" (the token was rejected).
-- `app` says who answered, once ready: "Chromaforge", or "LightCraft", whose control port has no sign-in.
local Json = require "Json"

local M = {}
M.__index = M

function M.new(o)
  return setmetatable({
    token = o.token, send = o.send, clock = o.clock or os.time, timeout = o.timeout or 3,
    reconnect = o.reconnect or function() end, on_state = o.on_state or function() end,
    state = "down", n = 0, queue = {}, inflight = nil, ignored = 0, auth_id = nil, auth_t0 = nil,
  }, M)
end

local function set_state(self, s)
  if self.state ~= s then
    self.state = s
    self.on_state(s)
  end
end

local function next_id(self)
  self.n = self.n + 1
  return self.n
end

local function transmit(self, id, method, params)
  self.send(Json.encode { id = id, method = method, params = params or {} })
end

local function pump(self)
  while self.state == "ready" and not self.inflight and #self.queue > 0 do
    local req = table.remove(self.queue, 1)
    req.id, req.t0 = next_id(self), self.clock()
    self.inflight = req
    transmit(self, req.id, req.method, req.params)
  end
end

local function finish(req, result, err)
  if req.cb then req.cb(result, err) end
end

function M:call(method, params, cb, opts)
  self.queue[#self.queue + 1] = { method = method, params = params or {}, cb = cb, safe = opts and opts.safe }
  pump(self)
end

function M:execute(command, params, cb, opts)
  self:call("engine.execute", { command = command, params = params or {} }, cb, opts)
end

function M:on_open()
  set_state(self, "authing")
  self.auth_id, self.auth_t0 = next_id(self), self.clock()
  transmit(self, self.auth_id, "auth", { token = self.token })
end

local function requeue(self)
  local req = self.inflight
  self.inflight = nil
  table.insert(self.queue, 1, req)
end

function M:on_closed()
  set_state(self, "down")
  self.auth_id = nil
  local req = self.inflight
  if req then
    if req.safe and not req.lost then
      req.lost = true
      requeue(self)
    else
      self.inflight = nil
      finish(req, nil, "connection lost; outcome unknown")
    end
  end
end

function M:fail_all(text)
  local req = self.inflight
  self.inflight = nil
  if req then finish(req, nil, text) end
  local q = self.queue
  self.queue = {}
  for _, r in ipairs(q) do finish(r, nil, text) end
end

function M:on_line(line)
  local obj = Json.decode(line)
  if type(obj) ~= "table" then
    self.ignored = self.ignored + 1
    return
  end
  if obj.closed == "idle" then
    -- Chromaforge closes idle connections after 5 minutes and announces it; whatever was in flight never ran
    set_state(self, "down")
    local req = self.inflight
    if req then
      if req.idle then
        self.inflight = nil
        finish(req, nil, "closed by Chromaforge (idle)")
      else
        req.idle = true
        requeue(self)
      end
    end
    self.reconnect()
    return
  end
  if obj.id ~= nil and obj.id == self.auth_id then
    self.auth_id = nil
    local res = type(obj.result) == "table" and obj.result or {}
    local open_port = not obj.ok and tostring(obj.error):find("unknown method `auth`", 1, true)
    if open_port or (obj.ok and res.authenticated) then
      self.app = open_port and "LightCraft" or "Chromaforge"
      set_state(self, "ready")
      pump(self)
    else
      set_state(self, "refused")
      self:fail_all(tostring(obj.error or "authentication refused"))
    end
    return
  end
  local req = self.inflight
  if not (req and obj.id ~= nil and obj.id == req.id) then
    self.ignored = self.ignored + 1
    return
  end
  if obj.ok then
    self.inflight = nil
    finish(req, type(obj.result) == "table" and obj.result or {}, nil)
  elseif type(obj.error) == "string" and obj.error:find("drew no frame", 1, true) and not req.noframe then
    -- Chromaforge never ran it, so sending it again is safe
    req.noframe = true
    requeue(self)
  else
    self.inflight = nil
    finish(req, nil, tostring(obj.error or "error"))
  end
  pump(self)
end

function M:tick()
  local now = self.clock()
  local req = self.inflight
  if req and now - req.t0 > self.timeout then
    self.inflight = nil
    finish(req, nil, "timeout")
  end
  if self.state == "authing" and self.auth_t0 and now - self.auth_t0 > self.timeout then
    set_state(self, "down")
    self.auth_id = nil
    self.reconnect()
  end
  pump(self)
end

return M
