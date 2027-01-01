-- Finding a running Chromaforge without being told anything: it writes `control-token-<port>` into its settings folder
-- once its control port is bound, so the file names give the ports and the contents the token. A leftover file from a
-- Chromaforge that has quit is skipped by probing its port. Pure Lua 5.1: the caller passes in the file system and the
-- probe.
--
--   Discover.find { dirs = {...}, list = fn(dir) -> names, read = fn(path) -> text|nil,
--                   probe = fn(port) -> "alive"|"dead", prefer = port|nil }
--     -> { port, token, dir, stale, others }  or  nil, reason
--
-- LightCraft's `--control` port writes no file and asks for no token. With no Chromaforge found, `fallback_port` is
-- tried, and comes back with an empty token.
local M = {}

local function find_chromaforge(o)
  local seen, cands = {}, {}
  for _, dir in ipairs(o.dirs or {}) do
    local here = {}
    for _, name in ipairs(o.list(dir) or {}) do
      local port = tostring(name):match("^control%-token%-(%d+)$")
      if port and not seen[tonumber(port)] then
        seen[tonumber(port)] = true
        here[#here + 1] = { port = tonumber(port), dir = dir, name = name }
      end
    end
    table.sort(here, function(a, b) return a.port < b.port end)
    for _, c in ipairs(here) do cands[#cands + 1] = c end
  end
  if #cands == 0 then return nil, "no Chromaforge control port found" end
  local live, stale = {}, 0
  for _, c in ipairs(cands) do
    if o.probe(c.port) == "alive" then live[#live + 1] = c else stale = stale + 1 end
  end
  if #live == 0 then return nil, "Chromaforge is not running with a control port" end
  local pick = live[1]
  for _, c in ipairs(live) do
    if o.prefer and c.port == o.prefer then pick = c end
  end
  local text = o.read(pick.dir .. "/" .. pick.name)
  local token = type(text) == "string" and text:gsub("%s+", "") or ""
  if token == "" then return nil, "could not read Chromaforge's control token" end
  return { port = pick.port, token = token, dir = pick.dir, stale = stale, others = #live - 1 }
end

function M.find(o)
  local found, why = find_chromaforge(o)
  if found then return found end
  if o.fallback_port and o.probe(o.fallback_port) == "alive" then
    return { port = o.fallback_port, token = "", stale = 0, others = 0 }
  end
  return nil, why
end

-- What LrHttp.get's headers say about a control port: a refused or timed-out connection is dead; anything else
-- (Chromaforge drops an HTTP request, so "connection lost" or a status) means something is listening.
function M.alive_from_http(headers)
  if type(headers) ~= "table" then return false end
  local err = headers.error
  if type(err) == "table" then
    local text = tostring(err.name or err.nativeCode or err.errorCode or ""):lower()
    if text:find("could not connect", 1, true) or text:find("refused", 1, true) or text:find("timed out", 1, true) then
      return false
    end
  end
  return true
end

return M
