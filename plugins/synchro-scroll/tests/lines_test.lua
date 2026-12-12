local t = require "lrtest"
local Lines = require "Lines"

t.test("returns only complete lines and keeps the rest", function()
  local b = Lines.new()
  local got = b:feed('{"a":1}\n{"b"')
  t.eq(#got, 1)
  t.eq(got[1], '{"a":1}')
  got = b:feed(':2}\n\n')
  t.eq(#got, 1)
  t.eq(got[1], '{"b":2}')
end)

t.test("handles CRLF and a message with no newline until later", function()
  local b = Lines.new()
  t.eq(#b:feed("abc"), 0)
  local got = b:feed("def\r\n")
  t.eq(got[1], "abcdef")
end)

t.test("drops a runaway line instead of growing forever", function()
  local b = Lines.new(16)
  t.eq(#b:feed(string.rep("x", 40)), 0)
  local got = b:feed("\nok\n")
  t.eq(got[1], "ok")
  t.eq(b.dropped, 1)
end)

t.done()
