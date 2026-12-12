-- Newline-delimited framing for socket text. LrSocket's `onMessage` hands over whatever the socket read, which may
-- hold half a message or several, so the wire is JSON lines and this buffer cuts them. Plain Lua 5.1.
--
--   local b = Lines.new(maxLine)    maxLine defaults to 1 MiB; a longer line is dropped (b.dropped counts them)
--   for _, line in ipairs(b:feed(chunk)) do ... end
local M = {}
M.__index = M

function M.new(max_line)
  return setmetatable({ buf = "", max = max_line or 1048576, dropped = 0, skipping = false }, M)
end

function M:feed(chunk)
  local out = {}
  if type(chunk) ~= "string" or chunk == "" then return out end
  local data = self.buf .. chunk
  self.buf = ""
  local pos = 1
  while true do
    local nl = data:find("\n", pos, true)
    if not nl then break end
    local line = data:sub(pos, nl - 1):gsub("\r$", "")
    pos = nl + 1
    if self.skipping then
      self.skipping = false
    elseif #line > self.max then
      self.dropped = self.dropped + 1
    elseif line ~= "" then
      out[#out + 1] = line
    end
  end
  local rest = data:sub(pos)
  if #rest > self.max then
    -- a runaway line: drop what we have and ignore the rest of it, up to its newline
    self.dropped = self.dropped + 1
    self.skipping = true
    rest = ""
  end
  self.buf = rest
  return out
end

-- Lines of a message that is already framed. LrSocket's `onMessage` delivers one line per call with the newline
-- stripped (seen live: a 207-byte JSON line arrived as 207 bytes), so a framer waiting for "\n" never fires.
-- Splits anyway, in case a message holds several lines.
function M.messages(text)
  local out = {}
  if type(text) ~= "string" then return out end
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    if line ~= "" then out[#out + 1] = line end
  end
  return out
end

return M
