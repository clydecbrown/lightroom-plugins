local t = require "lrtest"
local About = require "About"

t.test("the summary and the documentation address are given", function()
  t.ok(#About.SUMMARY > 40)
  t.ok(About.DOCS:find("^https://"))
end)
