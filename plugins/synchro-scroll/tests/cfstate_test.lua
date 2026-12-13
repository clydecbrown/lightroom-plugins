local t = require "lrtest"
local Mapping = require "Mapping"
local CfState = require "CfState"

local function real(p) return (p:gsub("^/tmp/", "/private/tmp/")) end
local M = Mapping.new({
  photos = { U1 = "p1", U2 = "p2" },
  collections = { ["/cat/x.lrcat:7"] = "alb7" },
}, real)

local function ls(over)
  local s = {
    selection = { ids = { "p2", "p1" }, active = "p1" }, source = { kind = "all" }, sourceLabel = "All Photographs",
  }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end
local function ui(module, view) return { ui = { module = module, view = view } } end

t.test("selection, active and module become a snapshot with LrC uuids", function()
  local s = CfState.read(ls(), ui("library", "squareGrid"), M, real)
  t.eq(s.module, "library")
  t.eq(s.active, "U1")
  t.eq(table.concat(s.selected, ","), "U2,U1")
  t.eq(s.view, "grid")
  t.eq(s.source.kind, "all")
  t.eq(s.missing, 0)
end)

t.test("view is only reported in the Library module; unknown modules are left out", function()
  t.eq(CfState.read(ls(), ui("develop", "detail"), M, real).view, nil)
  t.eq(CfState.read(ls(), ui("develop", "detail"), M, real).module, "develop")
  t.eq(CfState.read(ls(), ui("startup", nil), M, real).module, nil)
end)

t.test("photos not in the index are counted, not sent", function()
  local s = CfState.read(ls { selection = { ids = { "p1", "p9" }, active = "p9" } }, ui("library"), M, real)
  t.eq(table.concat(s.selected, ","), "U1")
  t.eq(s.active, nil)
  t.eq(s.missing, 1)
end)

t.test("an imported album becomes a collection; a Chromaforge-only album has no source", function()
  local s = CfState.read(ls { source = { kind = "album", id = "alb7" }, sourceLabel = "Five" }, ui("library"), M, real)
  t.eq(s.source.kind, "collection")
  t.eq(s.source.key, "/cat/x.lrcat:7")
  t.eq(s.source.name, "Five")
  t.eq(CfState.read(ls { source = { kind = "album", id = "mine" } }, ui("library"), M, real).source, nil)
  t.eq(CfState.read(ls { source = { kind = "memories" } }, ui("library"), M, real).source, nil)
end)

t.test("a library folder becomes a folder key with symlinks resolved", function()
  local s = CfState.read(ls { source = { kind = "libraryFolder" }, libraryFolder = "/tmp/pics/" }, ui("library"), M, real)
  t.eq(s.source.kind, "folder")
  t.eq(s.source.key, "/private/tmp/pics")
end)

t.test("an unreadable reply gives nil", function()
  t.eq(CfState.read(nil, ui("library"), M, real), nil)
  t.eq(CfState.read(ls(), nil, M, real), nil)
end)

t.done()
