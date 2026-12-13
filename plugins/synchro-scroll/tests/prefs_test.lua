local t = require "lrtest"
local Prefs = require "Prefs"

t.test("defaults: off, both directions", function()
  local p = Prefs.new({})
  t.eq(p:enabled(), false)
  t.eq(p:direction(), "both")
  t.eq(p:last_port(), nil)
end)

t.test("values survive and bad stored values fall back to the defaults", function()
  local store = {}
  local p = Prefs.new(store)
  p:set_enabled(true)
  p:set_direction("follow")
  p:set_last_port(19481)
  t.eq(Prefs.new(store):enabled(), true)
  t.eq(Prefs.new(store):direction(), "follow")
  t.eq(Prefs.new(store):last_port(), 19481)
  local bad = Prefs.new({ follow_enabled = "yes", follow_direction = 7, follow_last_port = "x" })
  t.eq(bad:enabled(), false)
  t.eq(bad:direction(), "both")
  t.eq(bad:last_port(), nil)
  p:set_direction("sideways")
  t.eq(p:direction(), "both")
end)

t.done()
