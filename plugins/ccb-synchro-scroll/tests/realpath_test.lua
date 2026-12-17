local t = require "lrtest"
local RealPath = require "RealPath"

t.test("cached answers are used and unknown paths come back unchanged", function()
  local calls = 0
  local r = RealPath.new(function(list)
    calls = calls + 1
    local m = {}
    for _, p in ipairs(list) do m[p] = (p:gsub("^/tmp/", "/private/tmp/")) end
    return m
  end)
  r:prime { "/tmp/a", "/tmp/b" }
  t.eq(r:real("/tmp/a"), "/private/tmp/a")
  t.eq(r:real("/elsewhere"), "/elsewhere")
  r:prime { "/tmp/a", "/tmp/b" }
  t.eq(calls, 1)
  r:prime { "/tmp/a", "/tmp/c" }
  t.eq(calls, 2)
  t.eq(r:real("/tmp/c"), "/private/tmp/c")
end)

t.test("a failed batch leaves paths unchanged and is retried next time", function()
  local fail = true
  local r = RealPath.new(function(list)
    if fail then return nil end
    local m = {}
    for _, p in ipairs(list) do m[p] = p .. "!" end
    return m
  end)
  r:prime { "/x" }
  t.eq(r:real("/x"), "/x")
  fail = false
  r:prime { "/x" }
  t.eq(r:real("/x"), "/x!")
end)

t.test("the shell script resolves symlinks, files and missing paths, one per line", function()
  local base = os.getenv("TMPDIR") or "/tmp"
  base = base:gsub("/$", "") .. "/realpath-test-" .. tostring(os.time()) .. tostring(math.random(1e6))
  assert(os.execute("mkdir -p '" .. base .. "/real/sub' && ln -s '" .. base .. "/real' '" .. base .. "/link' && touch '" .. base .. "/real/f.lrcat'"))
  local paths = { base .. "/link/sub", base .. "/link/f.lrcat", base .. "/nope/x", base .. "/link/sub/" }
  local script = RealPath.script(paths)
  local h = io.popen("/bin/sh -c " .. script)
  local out = h:read("*a")
  h:close()
  local lines = {}
  for l in (out .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
  local canon = io.popen("cd -P '" .. base .. "/real' && pwd -P"):read("*l")
  t.eq(lines[1], canon .. "/sub")
  t.eq(lines[2], canon .. "/f.lrcat")
  t.eq(lines[3], base .. "/nope/x")
  t.eq(lines[4], canon .. "/sub")
  os.execute("rm -r '" .. base .. "'")
end)

t.test("batch_via runs the script, reads the output file and pairs lines with paths", function()
  local ran, written
  local resolver = RealPath.batch_via(function(cmd) ran = cmd; return 0 end, "/tmp/out.txt", function(path)
    written = path
    return "/real/a\n/real/b\n"
  end)
  local m = resolver { "/a", "/b" }
  t.eq(m["/a"], "/real/a")
  t.eq(m["/b"], "/real/b")
  t.eq(written, "/tmp/out.txt")
  t.ok(ran:find("> '/tmp/out.txt'", 1, true), "redirects into the output file")
  -- a short or failed run gives no answer at all rather than a misaligned one
  t.eq(RealPath.batch_via(function() return 0 end, "/o", function() return "/real/a\n" end)({ "/a", "/b" }), nil)
  t.eq(RealPath.batch_via(function() return 1 end, "/o", function() return "" end)({ "/a" }), nil)
end)

t.done()
