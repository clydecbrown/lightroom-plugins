local t = require "lrtest"
local Json = require "Json"
local CfClient = require "CfClient"

-- a client wired to a recording "socket": `sent` holds the decoded requests, `reconnects` counts relay restarts
local function new(opts)
  local now = 0
  local sent, reconnects, states = {}, 0, {}
  local c = CfClient.new {
    token = "tok", timeout = 3, clock = function() return now end,
    send = function(line) sent[#sent + 1] = Json.decode(line) end,
    reconnect = function() reconnects = reconnects + 1 end,
    on_state = function(s) states[#states + 1] = s end,
  }
  if opts ~= "down" then
    c:on_open()
    c:on_line(Json.encode { id = sent[1].id, ok = true, result = { authenticated = true } })
  end
  return c, sent, function(v) now = v end, function() return reconnects end, states
end

local function reply(c, req, result) c:on_line(Json.encode { id = req.id, ok = true, result = result }) end

t.test("auth is the first request on a new connection and calls wait for it", function()
  local c, sent = new "down"
  local got
  c:call("ui.inspect", {}, function(r) got = r end)
  t.eq(#sent, 0)
  c:on_open()
  t.eq(#sent, 1)
  t.eq(sent[1].method, "auth")
  t.eq(sent[1].params.token, "tok")
  t.eq(c.state, "authing")
  reply(c, sent[1], { authenticated = true })
  t.eq(c.state, "ready")
  t.eq(#sent, 2)
  t.eq(sent[2].method, "ui.inspect")
  reply(c, sent[2], { x = 1 })
  t.eq(got.x, 1)
end)

t.test("only one request is in flight; the next goes out when the reply arrives", function()
  local c, sent = new()
  local order = {}
  c:call("a", {}, function() order[#order + 1] = "a" end)
  c:call("b", {}, function() order[#order + 1] = "b" end)
  t.eq(#sent, 2) -- auth + a
  reply(c, sent[2], {})
  t.eq(#sent, 3)
  t.eq(sent[3].method, "b")
  reply(c, sent[3], {})
  t.eq(table.concat(order, ","), "a,b")
end)

t.test("execute wraps engine.execute", function()
  local c, sent = new()
  c:execute("library.state", { x = 1 }, function() end)
  t.eq(sent[2].method, "engine.execute")
  t.eq(sent[2].params.command, "library.state")
  t.eq(sent[2].params.params.x, 1)
end)

t.test("an error reply reaches the callback as nil plus the text", function()
  local c, sent = new()
  local res, err = "unset", nil
  c:call("nope", {}, function(r, e) res, err = r, e end)
  c:on_line(Json.encode { id = sent[2].id, ok = false, error = "unknown method `nope`" })
  t.eq(res, nil)
  t.eq(err, "unknown method `nope`")
end)

t.test("a refused token fails the queue and does not retry", function()
  local c, sent, _, reconnects = new "down"
  local err
  c:call("a", {}, function(_, e) err = e end)
  c:on_open()
  c:on_line(Json.encode { id = sent[1].id, ok = false, error = "wrong control token" })
  t.eq(c.state, "refused")
  t.eq(err, "wrong control token")
  t.eq(reconnects(), 0)
end)

t.test("garbage, unknown ids and non-objects are counted and ignored", function()
  local c, sent = new()
  c:call("a", {}, function() end)
  c:on_line("not json")
  c:on_line("[1,2]")
  c:on_line(Json.encode { id = 999, ok = true, result = {} })
  t.eq(c.ignored, 3)
  t.eq(c.state, "ready")
  t.eq(sent[2].method, "a")
end)

t.test("a request with no reply times out and the next one proceeds", function()
  local c, sent, clock = new()
  local e1, e2
  c:call("a", {}, function(_, e) e1 = e end)
  c:call("b", {}, function(r, e) e2 = e; t.ok(r ~= nil or e ~= nil) end)
  clock(2.9); c:tick()
  t.eq(e1, nil)
  clock(3.1); c:tick()
  t.eq(e1, "timeout")
  t.eq(sent[3].method, "b")
  -- the late reply to a is not mistaken for b's
  reply(c, sent[2], { late = true })
  t.eq(e2, nil)
  t.eq(c.ignored, 1)
end)

t.test("the idle-close notice means the request never ran: reconnect, resend once after auth", function()
  local c, sent, _, reconnects = new()
  local got
  c:call("a", {}, function(r) got = r end)
  c:on_line(Json.encode { closed = "idle" })
  t.eq(c.state, "down")
  t.eq(reconnects(), 1)
  c:on_closed()
  c:on_open()
  t.eq(sent[#sent].method, "auth")
  reply(c, sent[#sent], { authenticated = true })
  t.eq(sent[#sent].method, "a")
  reply(c, sent[#sent], { ok = 1 })
  t.eq(got.ok, 1)
end)

t.test("a second idle notice for the same request fails it instead of looping", function()
  local c, sent = new()
  local err
  c:call("a", {}, function(_, e) err = e end)
  c:on_line(Json.encode { closed = "idle" })
  c:on_closed(); c:on_open(); reply(c, sent[#sent], { authenticated = true })
  c:on_line(Json.encode { closed = "idle" })
  t.eq(err, "closed by Chromaforge (idle)")
end)

t.test("a connection lost mid-request reports an unknown outcome unless the call is marked safe", function()
  local c, sent = new()
  local e1, got
  c:call("photo.rate", {}, function(_, e) e1 = e end)
  c:on_closed()
  t.eq(e1, "connection lost; outcome unknown")
  c:on_open(); reply(c, sent[#sent], { authenticated = true })
  c:call("library.state", {}, function(r) got = r end, { safe = true })
  c:on_closed()
  c:on_open(); reply(c, sent[#sent], { authenticated = true })
  t.eq(sent[#sent].method, "library.state")
  reply(c, sent[#sent], { n = 5 })
  t.eq(got.n, 5)
end)

t.test("'drew no frame' means the request never ran, so it is retried once", function()
  local c, sent = new()
  local got
  c:call("a", {}, function(r) got = r end)
  c:on_line(Json.encode { id = sent[2].id, ok = false, error = "the app drew no frame for 5 s" })
  t.eq(sent[3].method, "a")
  reply(c, sent[3], { fine = true })
  t.eq(got.fine, true)
end)

t.test("calls made while the connection is down are failed after the limit, not kept forever", function()
  local c = new "down"
  local err
  c:call("a", {}, function(_, e) err = e end)
  c:fail_all("disconnected")
  t.eq(err, "disconnected")
end)

t.test("state changes are reported once each", function()
  local _, _, _, _, states = new()
  t.eq(table.concat(states, ","), "authing,ready")
end)

t.done()
