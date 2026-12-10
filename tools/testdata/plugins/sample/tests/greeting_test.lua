local t = require "lrtest"
t.stub("LrStringUtils", { trimWhitespace = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end })
local Greeting = require "Greeting"

t.test("greets by trimmed name", function() t.eq(Greeting.hello("  Ann "), "Hello, Ann!") end)
t.test("greets nobody", function() t.eq(Greeting.hello(nil), "Hello, !") end)
t.done()
