local t = require "lrtest"
local Messages = require "Messages"

local function feed()
  local m = Messages.new(100)
  local n = 0
  return m, function(ev, fields)
    n = n + 1
    m:event(ev, fields, string.format("00:00:%02d", n))
  end
end

t.test("brief describes a snapshot in a few words", function()
  t.eq(Messages.brief { module = "develop", selected = { "a" }, source = { kind = "folder", name = "Trip" } },
    "Develop, 1 photo, Trip")
  t.eq(Messages.brief { module = "library", selected = { "a", "b", "c" }, source = { kind = "all" } },
    "Library, 3 photos, all photos")
  t.eq(Messages.brief { selected = {} }, "no photos")
  t.eq(Messages.brief(nil), "?")
end)

t.test("changes sent and received read as short messages with a direction", function()
  local m, ev = feed()
  ev("applied-cf", { what = "Develop, 1 photo", mismatch = "" })
  ev("applied-lrc", { what = "Library, 3 photos", mismatch = "" })
  local lines = m:lines()
  t.eq(lines[1], "00:00:02 \226\134\144 receive: Library, 3 photos")
  t.eq(lines[2], "00:00:01 \226\134\146 send: Develop, 1 photo")
end)

t.test("a change that did not fully apply says so", function()
  local m, ev = feed()
  ev("applied-cf", { what = "Book, 1 photo", mismatch = "module" })
  t.eq(m:lines()[1], "00:00:01 \226\134\146 send: Book, 1 photo (not fully applied: module)")
end)

t.test("the catalog check shows its counts", function()
  local m, ev = feed()
  ev("mapping-loaded", { matched = 1204, total = 1210 })
  ev("catalog-mismatch", { matched = 3, total = 1210 })
  local lines = m:lines()
  t.ok(lines[2]:find("Catalogs match (1204 of 1210 photos)", 1, true))
  t.ok(lines[1]:find("Catalogs don't match (3 of 1210 photos)", 1, true))
end)

t.test("noise events print nothing", function()
  local m, ev = feed()
  for _, name in ipairs { "perf", "settled-lrc", "sockets-open", "link-trusted", "cf-found", "cf-client", "relay-wait", "stopped" } do
    ev(name, {})
  end
  t.eq(#m:lines(), 0)
end)

t.test("a library without an import record says the catalogs do not match, on every attempt", function()
  local m, ev = feed()
  ev("index-missing", { why = "x" })
  ev("index-missing", { why = "x" })
  t.eq(#m:lines(), 2)
  t.ok(m:lines()[1]:find("don't match", 1, true))
end)

t.test("not found and closed connections are reported on every attempt, once each", function()
  local m, ev = feed()
  ev("cf-not-found", {})
  ev("relay-exit", { status = 1 }) -- the same attempt: not repeated
  ev("cf-not-found", {})
  ev("relay-exit", { status = 1 })
  t.eq(#m:lines(), 2)
  ev("connected", { app = "Chromaforge" })
  ev("link-down", { which = "receive" })
  ev("relay-exit", { status = 0 }) -- explained by the link-down just before
  ev("relay-exit", { status = 1 }) -- a later attempt that connected and closed again
  local lines = m:lines()
  t.eq(#lines, 5)
  t.ok(lines[1]:find("closed", 1, true))
  t.ok(lines[2]:find("closed", 1, true))
  t.ok(lines[3]:find("Connected", 1, true))
end)

t.test("a repeated problem is shown once until something else is said", function()
  local m, ev = feed()
  ev("cf-read-failed", { err = "boom" })
  ev("cf-read-failed", { err = "boom" })
  ev("cf-read-failed", { err = "other" })
  t.eq(#m:lines(), 2)
  ev("applied-cf", { what = "x", mismatch = "" })
  ev("cf-read-failed", { err = "other" })
  t.eq(#m:lines(), 4)
end)

t.test("the list keeps the newest `cap` messages and can be cleared", function()
  local m = Messages.new(3)
  for i = 1, 5 do m:event("connected", { app = "Chromaforge" }, "t" .. i) end
  local lines = m:lines()
  t.eq(#lines, 3)
  t.ok(lines[1]:find("t5", 1, true))
  t.ok(lines[3]:find("t3", 1, true))
  m:clear()
  t.eq(#m:lines(), 0)
end)

t.test("a refused control token is reported from the status", function()
  local m, ev = feed()
  ev("status", { text = "Chromaforge refused the control token" })
  ev("status", { text = "Connecting to Chromaforge" })
  t.eq(#m:lines(), 1)
end)

t.test("rows come oldest first with a kind each, and only the last `cap` are kept", function()
  local m = Messages.new(2)
  m:event("applied-cf", { what = "a", mismatch = "" }, "t1")
  m:event("link-down", {}, "t2")
  m:event("applied-lrc", { what = "b", mismatch = "" }, "t3")
  local rows = m:rows()
  t.eq(#rows, 2)
  t.eq(rows[1].kind, "warn")
  t.ok(rows[1].text:find("t2", 1, true))
  t.eq(rows[2].kind, "receive")
end)

t.done()
