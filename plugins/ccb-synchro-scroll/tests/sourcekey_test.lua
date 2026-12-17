local t = require "lrtest"
local Source = require "SourceKey"

t.test("folder keys drop a trailing slash but keep the root", function()
  t.eq(Source.folder_key("/a/b/"), "/a/b")
  t.eq(Source.folder_key("/a/b"), "/a/b")
  t.eq(Source.folder_key("/"), "/")
  t.eq(Source.folder_key(nil), nil)
end)

t.test("collection key is '<catalog path>:<local id>' and parses back", function()
  local key = Source.collection_key("/c/my catalog.lrcat", 42)
  t.eq(key, "/c/my catalog.lrcat:42")
  t.eq(Source.collection_id(key), 42)
  t.eq(Source.collection_id("no id here"), nil)
  t.eq(Source.collection_id("/c/x.lrcat:abc"), nil)
end)

t.test("same_source compares kind and key, and treats a missing source as unknown", function()
  local a = { kind = "folder", key = "/a/b" }
  t.ok(Source.same(a, { kind = "folder", key = "/a/b/" }))
  t.ok(not Source.same(a, { kind = "folder", key = "/a/c" }))
  t.ok(not Source.same(a, { kind = "collection", key = "/a/b" }))
  t.ok(Source.same(nil, a))
  t.ok(Source.same({ kind = "all", key = "all" }, { kind = "all", key = "" }))
end)

t.done()

t.test("outside Library only a collection source can be applied", function()
  t.ok(Source.applies_in("library", { kind = "folder", key = "/a" }))
  t.ok(Source.applies_in(nil, { kind = "all" }))
  t.ok(Source.applies_in("develop", { kind = "collection", key = "/c:1" }))
  t.ok(not Source.applies_in("develop", { kind = "folder", key = "/a" }))
  t.ok(not Source.applies_in("map", { kind = "all" }))
end)
