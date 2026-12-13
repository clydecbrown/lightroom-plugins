-- Symlink resolution for paths. Lua and the LrC SDK have no realpath, so one shell run resolves a whole batch
-- (`cd -P` + `pwd -P`), and the answers are cached. LrC reports real paths; Chromaforge keeps the ones it imported
-- (through /tmp, a symlinked folder), so those are the paths that need resolving. Plain Lua 5.1.
local M = {}
M.__index = M

local function quote(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end

-- `resolver(list) -> { [path] = resolved }` or nil when the batch failed (then nothing is cached, so it is retried).
function M.new(resolver)
  return setmetatable({ resolver = resolver, cache = {} }, M)
end

function M:prime(paths)
  local todo, seen = {}, {}
  for _, p in ipairs(paths or {}) do
    if type(p) == "string" and self.cache[p] == nil and not seen[p] then
      seen[p] = true
      todo[#todo + 1] = p
    end
  end
  if #todo == 0 then return end
  local got = self.resolver(todo)
  if type(got) ~= "table" then return end
  for p, r in pairs(got) do self.cache[p] = r end
end

function M:real(p)
  return self.cache[p] or p
end

-- One quoted argument for `/bin/sh -c`: prints one resolved path per input path, in order. A file's parent is
-- resolved and its name kept; a path that doesn't exist is printed unchanged.
function M.script(paths)
  local parts = {}
  for _, p in ipairs(paths) do
    p = tostring(p):gsub("[\r\n]", "?")
    if #p > 1 then p = p:gsub("/+$", "") end
    parts[#parts + 1] = "p=" .. quote(p) .. "; "
      .. 'if [ -d "$p" ]; then d=$p; b=; else d=${p%/*}; b=/${p##*/}; fi; '
      .. 'if r=$(cd -P -- "$d" 2>/dev/null && pwd -P); then '
      .. 'if [ -n "$b" ]; then echo "$r$b"; else echo "$r"; fi; else echo "$p"; fi'
  end
  return quote(table.concat(parts, "; "))
end

-- A resolver that runs M.script through `execute(command) -> status` (LrTasks.execute), into `out_path`, and reads
-- it back with `read(path) -> text|nil`.
function M.batch_via(execute, out_path, read)
  return function(paths)
    local status = execute("/bin/sh -c " .. M.script(paths) .. " > " .. quote(out_path))
    if status ~= 0 then return nil end
    local text = read(out_path)
    if type(text) ~= "string" then return nil end
    local lines = {}
    for l in text:gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
    if #lines ~= #paths then return nil end
    local out = {}
    for i, p in ipairs(paths) do out[p] = lines[i] end
    return out
  end
end

return M
