local t = require "lrtest"
local About = require "About"

t.test("the help text is the summary, then every setup step as a bullet", function()
  local text = About.help()
  t.ok(text:find(About.SUMMARY, 1, true))
  for _, step in ipairs(About.STEPS) do
    t.ok(text:find("\226\128\162 " .. step, 1, true), step)
  end
end)

t.test("the setup steps name the Chromaforge setting and the Synch checkbox", function()
  local text = About.help()
  t.ok(text:find("External Control", 1, true))
  t.ok(text:find('"Synch"', 1, true))
end)

t.test("a documentation address is given", function()
  t.ok(About.DOCS:find("^https://"))
end)
