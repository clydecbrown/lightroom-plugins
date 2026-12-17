local t = require "lrtest"
local Relay = require "Relay"

t.test("the command quotes the script path, passes the three ports, and hands the token over in the environment", function()
  local cmd = Relay.command("/Users/o'neil/My Plug/relay.sh", 19491, 19492, 19481, "ab12")
  t.eq(cmd, "SYNCHRO_TOKEN='ab12' /bin/bash '/Users/o'\\''neil/My Plug/relay.sh' 19491 19492 19481")
end)

t.test("backoff grows from 1 s to a 5 s ceiling", function()
  t.eq(Relay.backoff(1), 1)
  t.eq(Relay.backoff(2), 2)
  t.eq(Relay.backoff(3), 5)
  t.eq(Relay.backoff(40), 5)
end)

-- a fake world: the relay "runs" for the given durations, then we ask to stop
local function world(durations, stop_after)
  local w = { now = 0, runs = 0, slept = {}, log = {} }
  w.opts = {
    command = "relay",
    clock = function() return w.now end,
    run = function()
      w.runs = w.runs + 1
      w.now = w.now + (durations[w.runs] or 0)
      return 1
    end,
    sleep = function(s) w.slept[#w.slept + 1] = s; w.now = w.now + s end,
    stopped = function() return w.runs >= (stop_after or #durations) and #w.slept >= w.runs end,
    log = function(what, f) w.log[#w.log + 1] = { what, f } end,
  }
  return w
end

local function waits(w)
  local out = {}
  for _, l in ipairs(w.log) do
    if l[1] == "relay-wait" then out[#out + 1] = l[2].secs end
  end
  return table.concat(out, ",")
end

t.test("a relay that dies at once is restarted with a growing wait", function()
  local w = world({ 0.1, 0.1, 0.1, 0.1 })
  Relay.supervise(w.opts)
  t.eq(w.runs, 4)
  t.eq(waits(w), "1,2,5,5")
end)

t.test("a relay that ran a good while resets the wait", function()
  local w = world({ 0.1, 0.1, 60, 0.1 })
  Relay.supervise(w.opts)
  t.eq(waits(w), "1,2,1,2")
end)

t.test("stopping while waiting ends promptly and does not start another", function()
  local w = world({ 0.1 })
  w.opts.stopped = function() return w.runs >= 1 and #w.slept >= 2 end
  Relay.supervise(w.opts)
  t.eq(w.runs, 1)
  t.ok(#w.slept < 20, "sleeps in small slices, not one long wait")
end)

t.test("nothing starts when already stopped", function()
  local w = world({ 1 })
  w.opts.stopped = function() return true end
  Relay.supervise(w.opts)
  t.eq(w.runs, 0)
end)

t.done()
