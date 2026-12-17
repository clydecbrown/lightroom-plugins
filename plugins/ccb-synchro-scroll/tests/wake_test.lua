local t = require "lrtest"
local Wake = require "Wake"

local function rig()
  local r = { now = 0 }
  r.w = Wake.new(function() return r.now end)
  r.sleep = function(s) r.now = r.now + s end
  r.stopped = function() return false end
  return r
end

t.test("with no nudge the wait lasts the interval and the wake is a poll", function()
  local r = rig()
  local wake = r.w:wait(r.sleep, 0.1, r.stopped)
  t.eq(wake.kind, "poll")
  t.ok(r.now >= 0.1 and r.now < 0.12, "waited about 0.1 s, got " .. r.now)
  local wake2 = r.w:wait(r.sleep, 0.1, r.stopped)
  t.eq(wake2.kind, "poll")
  t.ok(wake2.since >= 0.1, "since the last tick")
end)

t.test("a nudge during the wait ends it early and is reported as a nudge", function()
  local r = rig()
  local n = 0
  local function sleep(s)
    r.now = r.now + s
    n = n + 1
    if n == 3 then r.w:nudge() end
  end
  local wake = r.w:wait(sleep, 0.1, r.stopped)
  t.eq(wake.kind, "nudge")
  t.ok(r.now < 0.05, "returned early, at " .. r.now)
  t.ok(wake.since >= 0 and wake.since < 0.02)
end)

t.test("a nudge between waits (during a tick) is not lost, and counts once", function()
  local r = rig()
  r.now = 5
  r.w:nudge()
  r.now = 5.04
  local wake = r.w:wait(r.sleep, 0.1, r.stopped)
  t.eq(wake.kind, "nudge")
  t.ok(math.abs(wake.since - 0.04) < 0.001, "waited 40 ms before the tick, got " .. wake.since)
  t.eq(r.now, 5.04) -- no sleeping at all
  t.eq(r.w:wait(r.sleep, 0.1, r.stopped).kind, "poll")
end)

t.test("several nudges before one wait keep the first time", function()
  local r = rig()
  r.w:nudge()
  r.now = 0.03
  r.w:nudge()
  local wake = r.w:wait(r.sleep, 0.1, r.stopped)
  t.ok(math.abs(wake.since - 0.03) < 0.001)
end)

t.test("a stop request ends the wait", function()
  local r = rig()
  local stop = false
  local function sleep(s)
    r.now = r.now + s
    if r.now >= 0.03 then stop = true end
  end
  r.w:wait(sleep, 10, function() return stop end)
  t.ok(r.now < 0.1)
end)

t.done()
