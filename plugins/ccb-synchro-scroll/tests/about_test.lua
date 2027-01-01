local t = require "lrtest"
local About = require "About"

t.test("the summary and the documentation address are given", function()
  t.ok(#About.SUMMARY > 40)
  t.ok(About.DOCS:find("^https://"))
end)

t.test("the Plug-in Manager logo is a 128 by 128 PNG", function()
  local f = io.open("ccb-synchro-scroll.lrdevplugin/logo.png", "rb")
  t.ok(f, "logo.png is in the plug-in folder")
  local head = f:read(24)
  f:close()
  t.ok(head:sub(1, 8) == "\137PNG\r\n\26\n")
  local function u32(s) return s:byte(1) * 16777216 + s:byte(2) * 65536 + s:byte(3) * 256 + s:byte(4) end
  t.ok(u32(head:sub(17, 20)) == 128 and u32(head:sub(21, 24)) == 128)
end)

t.done()
