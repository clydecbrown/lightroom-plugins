-- The short, text-message style list shown in the Synch window: what was sent to and received from Chromaforge or
-- LightCraft, and
-- why nothing is happening. It listens to the same events as the detailed log file and prints only the few that
-- matter to a person. Plain Lua 5.1.
--
--   local m = Messages.new(100)       keeps the newest 100 messages
--   m:event(name, fields, stamp)      feed one event; `stamp` is the time text put in front
--   m:lines()                         newest first
--   m:rows()                          oldest first, with each message's kind
--   m:clear()
--   Messages.brief(snapshot)          "Develop, 3 photos, Trip"
local M = {}
M.__index = M

local OUT, IN = "\226\134\146", "\226\134\144" -- arrows: send, receive

function M.brief(s)
  if type(s) ~= "table" then return "?" end
  local parts = {}
  if type(s.module) == "string" then parts[#parts + 1] = s.module:sub(1, 1):upper() .. s.module:sub(2) end
  local n = type(s.selected) == "table" and #s.selected or 0
  if n == 0 then
    parts[#parts + 1] = "no photos"
  else
    parts[#parts + 1] = n .. (n == 1 and " photo" or " photos")
  end
  local src = s.source
  if type(src) == "table" then
    if src.kind == "all" then
      parts[#parts + 1] = "all photos"
    elseif type(src.name) == "string" and src.name ~= "" then
      parts[#parts + 1] = src.name
    elseif src.kind then
      parts[#parts + 1] = tostring(src.kind)
    end
  end
  return table.concat(parts, ", ")
end

function M.new(cap)
  return setmetatable({ cap = cap or 100, items = {}, explained = {}, missing = {}, last_problem = {} }, M)
end

function M:lines()
  local out = {}
  for i = #self.items, 1, -1 do out[#out + 1] = self.items[i].stamp .. " " .. self.items[i].text end
  return out
end

-- Oldest first, as { text, kind } (kind: send, receive, info, warn or problem), for a window that shows them in order.
function M:rows()
  local out = {}
  for i, it in ipairs(self.items) do out[i] = { text = it.stamp .. " " .. it.text, kind = it.kind } end
  return out
end

function M:clear()
  self.items, self.explained, self.missing, self.last_problem, self.app = {}, {}, {}, {}, nil
end

function M:add(stamp, text, kind)
  self.items[#self.items + 1] = { stamp = stamp, text = text, kind = kind }
  while #self.items > self.cap do table.remove(self.items, 1) end
end

local function moved(arrow, word, f)
  local text = arrow .. " " .. (f.app or word) .. ": " .. tostring(f.what or "?")
  if type(f.mismatch) == "string" and f.mismatch ~= "" then
    text = text .. " (not fully applied: " .. f.mismatch .. ")"
  end
  return text
end

-- The text and kind for an event, or nil when it isn't worth showing. A "problem" that repeats is shown once.
local function describe(self, ev, f)
  if ev == "applied-cf" then return moved(OUT, "send", f), "send" end
  if ev == "applied-lrc" then return moved(IN, "receive", f), "receive" end
  local app = f.app or self.app or "Chromaforge"
  local who = f.app or "" -- repeats and explanations are tracked for each app
  if ev == "connected" then
    self.app, self.missing[who] = f.app, nil
    return "Connected to " .. tostring(f.app), "info"
  end
  if ev == "link-down" then
    self.explained[who] = true
    return "Connection to " .. app .. " closed", "warn"
  end
  if ev == "cf-not-found" then
    self.explained[who] = true
    -- said once until it connects: the search goes on every few seconds
    if f.app and self.missing[who] then return nil end
    self.missing[who] = true
    if f.app then return f.app .. " not found", "info" end
    return "Not found: is Chromaforge (External Control on) or LightCraft (--control) running?", "warn"
  end
  if ev == "relay-exit" then
    if self.explained[who] then
      self.explained[who] = nil
      return nil
    end
    return "Connection to " .. app .. " closed", "warn"
  end
  if ev == "index-missing" then
    return "Catalogs don't match: " .. app .. "'s library has no import of this catalog", "warn"
  end
  if ev == "catalog-mismatch" then
    return string.format("Catalogs don't match (%s of %s photos)", tostring(f.matched), tostring(f.total)), "warn"
  end
  if ev == "mapping-loaded" then
    if f.total then
      local with = f.app and " with " .. f.app or ""
      return string.format("Catalogs match%s (%s of %s photos)", with, tostring(f.matched), tostring(f.total)), "info"
    end
    return "Catalogs match", "info"
  end
  if ev == "library-changed" then return app .. " opened another library", "info" end
  if ev == "status" and type(f.text) == "string" and f.text:find("Chromaforge refused", 1, true) then
    return "Chromaforge refused the control token", "warn"
  end
  if ev == "cf-read-failed" or ev == "tick-error" or ev == "socket-error" or ev == "crashed" or ev == "no-token" then
    local why = f.err or f.why
    return "Problem" .. (f.app and " (" .. f.app .. ")" or "") .. ": " .. (why and tostring(why) or ev), "problem"
  end
  return nil
end

function M:event(ev, fields, stamp)
  local text, kind = describe(self, ev, fields or {})
  if not text then return end
  local who = fields and fields.app or ""
  if kind == "problem" then
    if text == self.last_problem[who] then return end
    self.last_problem[who] = text
  else
    self.last_problem[who] = nil
  end
  self:add(stamp or "", text, kind)
end

return M
