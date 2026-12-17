-- The check that the thing talking to LrC's sockets is the relay the plug-in started, not a stranger. The plug-in
-- makes a random token per run, hands it to relay.sh in its environment, and trusts the link only after the relay's
-- first line is {"t":"hello","token":"<that token>"}. Plain Lua 5.1; the random bytes come from the caller.
local Json = require "Json"

local M = {}

-- `read_bytes(n)` returns n random bytes (from /dev/urandom) or nil. Result: 32 hex characters, or nil.
function M.new_token(read_bytes)
  local bytes = read_bytes(16)
  if type(bytes) ~= "string" or #bytes ~= 16 then return nil end
  return (bytes:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

function M.accepts(expected, line)
  if type(expected) ~= "string" or expected == "" or type(line) ~= "string" then return false end
  local obj = Json.decode(line)
  return type(obj) == "table" and obj.t == "hello" and obj.token == expected
end

return M
