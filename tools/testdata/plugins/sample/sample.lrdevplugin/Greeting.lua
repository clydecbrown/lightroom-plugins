local LrStringUtils = import "LrStringUtils"

local Greeting = {}

function Greeting.hello(name)
  return "Hello, " .. LrStringUtils.trimWhitespace(name or "") .. "!"
end

return Greeting
