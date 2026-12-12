-- A small JSON encoder/decoder. LrC ships none. Plain Lua 5.1, no SDK calls.
--
--   Json.encode(value)  -> string. Tables with 1..n keys are arrays (an empty table is "[]"), others are objects with
--                          sorted keys, so the output is stable.
--   Json.decode(text)   -> value, or nil + message when the text isn't exactly one JSON value. null decodes to nil.
local M = {}

local escapes = {
  ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t", ["\b"] = "\\b", ["\f"] = "\\f",
}

local function quote(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    return escapes[c] or string.format("\\u%04x", c:byte())
  end) .. '"'
end

local function is_array(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  for i = 1, n do
    if t[i] == nil then return false end
  end
  return true
end

local function enc(v, out, depth)
  if depth > 32 then error("too deep") end
  local ty = type(v)
  if ty == "string" then
    out[#out + 1] = quote(v)
  elseif ty == "number" then
    if v ~= v or v == math.huge or v == -math.huge then error("not a finite number") end
    out[#out + 1] = (v == math.floor(v) and math.abs(v) < 1e15) and string.format("%d", v) or string.format("%.14g", v)
  elseif ty == "boolean" then
    out[#out + 1] = tostring(v)
  elseif ty == "table" then
    if is_array(v) then
      out[#out + 1] = "["
      for i = 1, #v do
        if i > 1 then out[#out + 1] = "," end
        enc(v[i], out, depth + 1)
      end
      out[#out + 1] = "]"
    else
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = tostring(k) end
      table.sort(keys)
      out[#out + 1] = "{"
      for i, k in ipairs(keys) do
        if i > 1 then out[#out + 1] = "," end
        out[#out + 1] = quote(k) .. ":"
        local x = v[k]
        if x == nil then x = v[tonumber(k)] end
        enc(x, out, depth + 1)
      end
      out[#out + 1] = "}"
    end
  else
    error("can't encode a " .. ty)
  end
end

function M.encode(v)
  local out = {}
  enc(v, out, 0)
  return table.concat(out)
end

local function utf8char(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
  if cp < 0x10000 then
    return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
  end
  return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64,
    0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

local unescapes = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function dec(s, i, depth)
  if depth > 32 then error("too deep") end
  i = s:find("%S", i) or error("unexpected end")
  local c = s:sub(i, i)
  if c == "{" then
    local obj = {}
    i = s:find("%S", i + 1) or error("unexpected end")
    if s:sub(i, i) == "}" then return obj, i + 1 end
    while true do
      local k
      i = s:find("%S", i) or error("unexpected end")
      if s:sub(i, i) ~= '"' then error("expected a key at " .. i) end
      k, i = dec(s, i, depth + 1)
      i = s:find("%S", i) or error("unexpected end")
      if s:sub(i, i) ~= ":" then error("expected : at " .. i) end
      obj[k], i = dec(s, i + 1, depth + 1)
      i = s:find("%S", i) or error("unexpected end")
      local d = s:sub(i, i)
      i = i + 1
      if d == "}" then return obj, i end
      if d ~= "," then error("expected , or } at " .. (i - 1)) end
    end
  elseif c == "[" then
    local arr, n = {}, 0
    i = s:find("%S", i + 1) or error("unexpected end")
    if s:sub(i, i) == "]" then return arr, i + 1 end
    while true do
      local v
      v, i = dec(s, i, depth + 1)
      n = n + 1
      arr[n] = v
      i = s:find("%S", i) or error("unexpected end")
      local d = s:sub(i, i)
      i = i + 1
      if d == "]" then return arr, i end
      if d ~= "," then error("expected , or ] at " .. (i - 1)) end
    end
  elseif c == '"' then
    local buf, j = {}, i + 1
    while true do
      local k = s:find('["\\]', j) or error("unterminated string")
      buf[#buf + 1] = s:sub(j, k - 1)
      if s:sub(k, k) == '"' then return table.concat(buf), k + 1 end
      local e = s:sub(k + 1, k + 1)
      if e == "u" then
        local hex = s:sub(k + 2, k + 5)
        if not hex:match("^%x%x%x%x$") then error("bad \\u escape") end
        local cp = tonumber(hex, 16)
        j = k + 6
        if cp >= 0xD800 and cp < 0xDC00 and s:sub(j, j + 1) == "\\u" then
          local lo = tonumber(s:sub(j + 2, j + 5), 16)
          if lo and lo >= 0xDC00 and lo < 0xE000 then
            cp = 0x10000 + (cp - 0xD800) * 1024 + (lo - 0xDC00)
            j = j + 6
          end
        end
        buf[#buf + 1] = utf8char(cp)
      else
        buf[#buf + 1] = unescapes[e] or error("bad escape")
        j = k + 2
      end
    end
  elseif s:sub(i, i + 3) == "true" then
    return true, i + 4
  elseif s:sub(i, i + 4) == "false" then
    return false, i + 5
  elseif s:sub(i, i + 3) == "null" then
    return nil, i + 4
  else
    local num = s:match("^-?%d+%.?%d*[eE]?[+-]?%d*", i)
    local n = num and tonumber(num)
    if not n then error("unexpected character at " .. i) end
    return n, i + #num
  end
end

function M.decode(text)
  if type(text) ~= "string" then return nil, "not a string" end
  local ok, v, i = pcall(dec, text, 1, 0)
  if not ok then return nil, (tostring(v):gsub("^.-:%d+: ", "")) end
  if text:find("%S", i) then return nil, "trailing characters" end
  return v
end

return M
