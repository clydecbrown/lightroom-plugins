local t = require "lrtest"
local Snapshot = require "Snapshot"

t.test("equal ignores selection order and bookkeeping fields", function()
  local a = { module = "library", active = "u1", selected = { "u2", "u1" }, seq = 1, origin = "lrc" }
  local b = { module = "library", active = "u1", selected = { "u1", "u2" }, seq = 9, origin = "cf" }
  t.ok(Snapshot.equal(a, b))
end)

t.test("differs on module, active or selection", function()
  local a = { module = "library", active = "u1", selected = { "u1" } }
  t.ok(not Snapshot.equal(a, { module = "develop", active = "u1", selected = { "u1" } }))
  t.ok(not Snapshot.equal(a, { module = "library", active = "u2", selected = { "u1" } }))
  t.ok(not Snapshot.equal(a, { module = "library", active = "u1", selected = { "u1", "u3" } }))
end)

t.test("a missing view on either side means 'don't care'", function()
  local a = { module = "library", active = "u1", selected = { "u1" } }
  local b = { module = "library", active = "u1", selected = { "u1" }, view = "loupe" }
  t.ok(Snapshot.equal(a, b))
  t.ok(not Snapshot.equal({ module = "library", view = "grid", selected = {} }, { module = "library", view = "loupe", selected = {} }))
end)

t.test("changes lists the fields that differ", function()
  local c = Snapshot.changes({ module = "library", selected = { "a" } }, { module = "develop", selected = { "a" } })
  t.eq(table.concat(c, ","), "module")
  c = Snapshot.changes(nil, { module = "develop", selected = {} })
  t.ok(#c >= 1)
end)

t.test("sanitize drops unknown fields, fixes types and caps the selection", function()
  local s = Snapshot.sanitize({ module = "develop", active = 5, selected = { "a", 7, "b" }, evil = "x", view = "loupe" }, 2)
  t.eq(s.module, "develop")
  t.eq(s.active, nil)
  t.eq(#s.selected, 2)
  t.eq(s.evil, nil)
  t.eq(Snapshot.sanitize("nope"), nil)
  t.eq(Snapshot.sanitize({ module = "bogus", selected = {} }).module, nil)
end)

t.done()
