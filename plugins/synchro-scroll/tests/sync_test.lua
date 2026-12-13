local t = require "lrtest"
local Sync = require "Sync"

local function new(origin)
  local now = 0
  local s = Sync.new { origin = origin, quiet = 0.5, clock = function() return now end }
  return s, function(v) now = v end
end

local A = { module = "library", active = "u1", selected = { "u1" } }
local B = { module = "library", active = "u2", selected = { "u2" } }

t.test("the first local state is sent, an unchanged one isn't", function()
  local s = new("lrc")
  local out = s:local_state(A)
  t.ok(out ~= nil)
  t.eq(out.origin, "lrc")
  t.eq(out.seq, 1)
  t.eq(s:local_state(A), nil)
  local out2 = s:local_state(B)
  t.eq(out2.seq, 2)
end)

t.test("remote snapshots from our own origin or older seq are dropped", function()
  local s = new("lrc")
  t.eq(s:remote({ origin = "lrc", epoch = 1, seq = 1, module = "library", selected = {} }), nil)
  t.ok(s:remote({ origin = "cf", epoch = 1, seq = 5, module = "library", active = "u3", selected = { "u3" } }) ~= nil)
  t.eq(s:remote({ origin = "cf", epoch = 1, seq = 5, module = "develop", selected = {} }), nil)
  t.eq(s:remote({ origin = "cf", epoch = 1, seq = 4, module = "develop", selected = {} }), nil)
  t.ok(s:remote({ origin = "cf", epoch = 1, seq = 6, module = "develop", selected = {} }) ~= nil)
end)

t.test("a new epoch from the peer resets the sequence", function()
  local s = new("lrc")
  t.ok(s:remote({ origin = "cf", epoch = 1, seq = 50, module = "library", selected = {} }) ~= nil)
  t.ok(s:remote({ origin = "cf", epoch = 2, seq = 1, module = "develop", selected = {} }) ~= nil)
end)

t.test("a remote snapshot equal to our state is not applied", function()
  local s = new("lrc")
  s:local_state(A)
  t.eq(s:remote({ origin = "cf", epoch = 1, seq = 1, module = "library", active = "u1", selected = { "u1" } }), nil)
end)

t.test("echo: applying a remote state doesn't send it back", function()
  local s, set = new("lrc")
  s:local_state(A)
  local apply = s:remote({ origin = "cf", epoch = 1, seq = 1, module = "library", active = "u2", selected = { "u2" } })
  t.ok(apply ~= nil)
  s:applied(apply)
  set(0.1)
  -- LrC's observer fires with the applied state: nothing to send, even mid-window
  t.eq(s:local_state(B), nil)
  set(1.0)
  t.eq(s:local_state(B), nil)
end)

t.test("during the quiet window a different local state is held, then sent after it", function()
  local s, set = new("lrc")
  s:local_state(A)
  s:applied(s:remote({ origin = "cf", epoch = 1, seq = 1, module = "library", active = "u2", selected = { "u2" } }))
  set(0.2)
  local out, why = s:local_state({ module = "develop", active = "u2", selected = { "u2" } })
  t.eq(out, nil)
  t.eq(why, "quiet")
  set(0.6)
  out = s:local_state({ module = "develop", active = "u2", selected = { "u2" } })
  t.ok(out ~= nil)
  t.eq(out.module, "develop")
end)

t.test("a newer remote snapshot is applied even when we have local state", function()
  local s = new("lrc")
  s:local_state(A)
  local apply = s:remote({ origin = "cf", epoch = 1, seq = 1, module = "library", active = "u9", selected = { "u9" } })
  t.eq(apply.active, "u9")
end)

t.test("a part that didn't apply is kept, not reported back as a user change", function()
  local s, set = new("lrc")
  s:local_state(A)
  local wanted = { module = "library", active = "u2", selected = { "u2" }, source = { kind = "folder", key = "/x" } }
  s:applied(wanted)
  -- the app ends up on 'all' instead (folder not found): record the real state
  local actual = { module = "library", active = "u2", selected = { "u2" }, source = { kind = "all", key = "all" } }
  s:applied(actual)
  set(2)
  t.eq(s:local_state(actual), nil)
  -- but a real change afterwards is sent
  t.ok(s:local_state({ module = "library", active = "u3", selected = { "u3" }, source = actual.source }) ~= nil)
end)

t.test("record notes the real state without extending the quiet window", function()
  local s, clock = new("lrc")
  clock(0)
  s:applied(A)
  clock(0.3)
  s:record(B) -- what the app really showed after settling
  clock(0.4)
  t.eq(s:local_state(B), nil) -- it is the last synced state: nothing to send
  local out, why = s:local_state(A)
  t.eq(out, nil)
  t.eq(why, "quiet") -- still inside the 0.5 s window that started at the apply
  clock(0.6)
  t.ok(s:local_state(A) ~= nil, "after the window the difference is a real change")
end)

t.done()
