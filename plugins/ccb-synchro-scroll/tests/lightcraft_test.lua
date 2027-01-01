local t = require "lrtest"
local CfApply = require "CfApply"
local CfClient = require "CfClient"
local CfState = require "CfState"
local Discover = require "Discover"
local Json = require "Json"
local Mapping = require "Mapping"
local Messages = require "Messages"

local function find(files, alive)
  local names = {}
  for path in pairs(files) do names[#names + 1] = path:match("[^/]+$") end
  return Discover.find {
    dirs = { "/cfg" }, fallback_port = 7980,
    list = function() return names end,
    read = function(path) return files[path] end,
    probe = function(port) return alive[port] and "alive" or "dead" end,
  }
end

t.test("with no Chromaforge, LightCraft's port is used without a token", function()
  local r = find({}, { [7980] = true })
  t.eq(r.port, 7980)
  t.eq(r.token, "")
  local stale = find({ ["/cfg/control-token-7000"] = "x" }, { [7980] = true })
  t.eq(stale.port, 7980)
end)

t.test("a running Chromaforge wins over the fallback port", function()
  local r = find({ ["/cfg/control-token-19481"] = "abc" }, { [19481] = true, [7980] = true })
  t.eq(r.port, 19481)
  t.eq(r.token, "abc")
end)

t.test("nothing listening anywhere is still nothing found", function()
  t.eq(find({}, {}), nil)
end)

local function client()
  local sent = {}
  local c = CfClient.new { token = "", send = function(line) sent[#sent + 1] = Json.decode(line) end,
    clock = function() return 0 end }
  c:on_open()
  return c, sent
end

t.test("an app with no auth method is LightCraft and is ready", function()
  local c, sent = client()
  c:on_line(Json.encode { id = sent[1].id, ok = false, error = "unknown method `auth`" })
  t.eq(c.state, "ready")
  t.eq(c.app, "LightCraft")
end)

t.test("a rejected token is still a refusal, and a good one is Chromaforge", function()
  local c, sent = client()
  c:on_line(Json.encode { id = sent[1].id, ok = false, error = "wrong control token" })
  t.eq(c.state, "refused")
  local d, s2 = client()
  d:on_line(Json.encode { id = s2[1].id, ok = true, result = { authenticated = true } })
  t.eq(d.app, "Chromaforge")
end)

local EMPTY = Mapping.new({ photos = {}, collections = {} })

local function read(view, right, previous)
  return CfState.read({ selection = {}, source = { kind = "all" } },
    { ui = { view = view, right = right, lastGrid = "squareGrid" } }, EMPTY, nil, previous)
end

t.test("a LightCraft view and panel are read as an LrC module", function()
  t.eq(read("squareGrid", "edit").module, "library") -- the panel stays open behind the grid
  t.eq(read("detail", "none").module, "library")
  t.eq(read("detail", "info").module, "library")
  for _, right in ipairs { "edit", "profiles", "crop", "remove", "masking", "redEye", "negative" } do
    t.eq(read("detail", right).module, "develop")
  end
  t.eq(read("reference", "edit").module, "develop")
  t.eq(read("map", "none").module, "map")
  t.eq(read("detail", "none").view, "loupe")
  t.eq(read("squareGrid", "none").view, "grid")
end)

t.test("the versions and history panels keep the module there was", function()
  t.eq(read("detail", "versions", "develop").module, "develop")
  t.eq(read("detail", "activity", "library").module, "library")
  t.eq(read("detail", "activity").module, "library")
end)

t.test("a module Chromaforge reports is used as it is", function()
  local s = CfState.read({ selection = {} }, { ui = { module = "develop", view = "detail" } }, EMPTY)
  t.eq(s.module, "develop")
  t.eq(s.panel, nil)
end)

local function apply(module, view, right)
  local sets = {}
  local c = {
    execute = function(_, _, _, cb) cb({}) end,
    call = function(_, method, params, cb)
      t.eq(method, "ui.set")
      sets[#sets + 1] = params
      cb({})
    end,
  }
  local result
  local current = read(view, right)
  CfApply.run(c, EMPTY, { module = module, selected = {} }, { current = current }, function(r) result = r end)
  return sets[1], result
end

t.test("LrC modules are applied to LightCraft as views and panels", function()
  local p = apply("develop", "squareGrid", "none")
  t.eq(p.view, "detail")
  t.eq(p.right, "edit")
  p = apply("develop", "squareGrid", "crop")
  t.eq(p.view, "detail")
  t.eq(p.right, "edit")
  p = apply("library", "detail", "edit")
  t.eq(p.right, "none")
  t.eq(p.view, nil)
  p = apply("library", "map", "info")
  t.eq(p.view, "squareGrid")
  t.eq(p.right, nil)
  t.eq(apply("map", "detail", "none").view, "map")
end)

t.test("a module LightCraft already shows, or has no equivalent for, changes nothing", function()
  t.eq((apply("develop", "detail", "masking")), nil)
  t.eq((apply("library", "squareGrid", "edit")), nil)
  local p, result = apply("print", "detail", "none")
  t.eq(p, nil)
  t.eq(result.module, "unsupported")
end)

t.test("a collection with two index keys is reported by its path key", function()
  for _ = 1, 20 do
    local colls = {}
    for i = 1, 10 do
      colls["lrcat:87E2747D-29A8:" .. i] = 100 + i
      colls["/cat/x.lrcat:" .. i] = 100 + i
    end
    local m = Mapping.new { photos = {}, collections = colls }
    for i = 1, 10 do t.eq(m.coll_of[100 + i], "/cat/x.lrcat:" .. i) end
    t.eq(m:album_for_key("/cat/x.lrcat:3"), 103)
  end
end)

t.test("messages name the app connected to", function()
  local m = Messages.new(10)
  m:event("connected", { app = "LightCraft" }, "t")
  m:event("library-changed", {}, "t")
  t.eq(m:lines()[2], "t Connected to LightCraft")
  t.eq(m:lines()[1], "t LightCraft opened another library")
end)

t.done()
