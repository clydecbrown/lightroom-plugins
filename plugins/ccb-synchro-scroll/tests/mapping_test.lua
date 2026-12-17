local t = require "lrtest"
local Mapping = require "Mapping"

-- stand-in for the filesystem: /tmp is a symlink to /private/tmp
local function real(p) return (p:gsub("^/tmp/", "/private/tmp/")) end

local INDEX = {
  photos = { ["AAAA-1"] = "p1", ["bbbb-2"] = "p2" },
  collections = { ["/tmp/cat/x.lrcat:7"] = "alb7", ["/private/tmp/cat/x.lrcat:9"] = "alb9" },
}

t.test("photo uuids map to Chromaforge ids, ignoring case, and unknown ones are reported", function()
  local m = Mapping.new(INDEX, real)
  local ids, missing = m:cf_ids { "aaaa-1", "BBBB-2", "zzzz" }
  t.eq(table.concat(ids, ","), "p1,p2")
  t.eq(table.concat(missing, ","), "zzzz")
end)

t.test("ids map back to uuids, unknown ones reported", function()
  local m = Mapping.new(INDEX, real)
  local uuids, missing = m:uuids { "p2", "p1", "p9" }
  t.eq(table.concat(uuids, ","), "bbbb-2,AAAA-1")
  t.eq(table.concat(missing, ","), "p9")
end)

t.test("collection keys compare with the catalog path's symlinks resolved", function()
  local m = Mapping.new(INDEX, real)
  t.eq(m.album_of["/private/tmp/cat/x.lrcat:7"], "alb7")
  t.eq(m.album_of["/private/tmp/cat/x.lrcat:9"], "alb9")
  t.eq(m.coll_of["alb7"], "/private/tmp/cat/x.lrcat:7")
  t.eq(m:album_for_key("/tmp/cat/x.lrcat:7"), "alb7")
  t.eq(m:album_for_key("/private/tmp/cat/x.lrcat:8"), nil)
end)

t.test("a missing or malformed index maps nothing instead of failing", function()
  local m = Mapping.new(nil, real)
  local ids, missing = m:cf_ids { "a" }
  t.eq(#ids, 0)
  t.eq(#missing, 1)
  local m2 = Mapping.new({ photos = "no", collections = 5 }, real)
  t.eq(#m2:uuids { "p1" }, 0)
end)

t.test("folder keys: symlinks resolved, trailing slash removed, root kept", function()
  t.eq(Mapping.folder_key("/tmp/pics/", real), "/private/tmp/pics")
  t.eq(Mapping.folder_key("/", real), "/")
  t.eq(Mapping.folder_key(nil, real), nil)
end)

t.done()

t.test("overlap counts how many of the catalog's photos the index knows, ignoring case", function()
  local m = Mapping.new({ photos = { AB = "p1", CD = "p2" } })
  local matched, total = m:overlap { "ab", "CD", "EF", "GH" }
  t.eq(matched, 2)
  t.eq(total, 4)
  matched, total = m:overlap {}
  t.eq(matched, 0)
  t.eq(total, 0)
end)
