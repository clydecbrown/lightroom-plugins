-- The probe: watches LrC's navigation state, logs every change with a timestamp, and (depending on the mode) sends
-- snapshots to the bridge helper and applies the ones that come back. SDK calls live here; the decisions (what changed,
-- echo, ordering) are in Snapshot.lua and Sync.lua, which have tests.
local LrApplication = import "LrApplication"
local LrApplicationView = import "LrApplicationView"
local LrDate = import "LrDate"
local LrLogger = import "LrLogger"
local LrTasks = import "LrTasks"
local Json = require "Json"
local Snapshot = require "Snapshot"
local Source = require "SourceKey"
local Sync = require "Sync"
local Transport = require "Transport"

local M = {}
M.__index = M

local COCOA_TO_UNIX = 978307200
local MAX_UUIDS = 300 -- a bigger selection is cut for the wire (and noted in the log)
local LOG_LINES = 14

local logger = LrLogger("SynchroScroll")
logger:enable("logfile") -- ~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SynchroScroll.log

local function now() return LrDate.currentTime() + COCOA_TO_UNIX end
M.now = now

function M.new(o)
  local self = setmetatable({}, M)
  self.props = o.props
  self.context = o.context
  self.cfg = o.cfg -- { python, bridge, cf_port, token_file, index, spool_dir }
  self.sync = Sync.new { origin = "lrc", quiet = 0.5, clock = now, epoch = math.floor(now()) }
  self.uuids = {}
  self.lines = {}
  self.stats = { events = 0, obs_sel = 0, obs_src = 0, poll_sel = 0, poll_only = 0, module = 0, filter = 0,
                 sent = 0, recv = 0, applied = 0, dropped = 0 }
  self.hint = false -- an observer has fired since the last evaluation
  self.stopped = false
  self.tick_n = 0
  return self
end

function M:log(ev, fields)
  local parts = { string.format("ts=%.4f", now()), "ev=" .. ev }
  for k, v in pairs(fields or {}) do parts[#parts + 1] = k .. "=" .. tostring(v) end
  table.sort(parts, function(a, b)
    if a:sub(1, 3) == "ts=" then return b:sub(1, 3) ~= "ts=" end
    if b:sub(1, 3) == "ts=" then return false end
    if a:sub(1, 3) == "ev=" then return b:sub(1, 3) ~= "ev=" end
    if b:sub(1, 3) == "ev=" then return false end
    return a < b
  end)
  local line = table.concat(parts, " ")
  logger:trace(line)
  self.stats.events = self.stats.events + 1
  local short = line:gsub("^ts=%d+%.(%d+)", "%1"):sub(1, 110)
  self.lines[#self.lines + 1] = short
  while #self.lines > LOG_LINES do table.remove(self.lines, 1) end
  self:refresh()
end

function M:refresh()
  local s, p = self.stats, self.props
  local conn = ""
  if self.transport and self.transport.connected then
    conn = string.format(" | helper: out %s, in %s", self.transport.connected.send and "connected" or "-",
      self.transport.connected.receive and "connected" or "-")
  end
  p.status = string.format(
    "%s%s\nselection: observer %d, poll %d (poll-only %d) | source observer %d | module %d | filter %d\n" ..
    "sent %d, received %d, applied %d, dropped %d",
    self.transport and self.transport.describe or "no transport (observe only)", conn,
    s.obs_sel, s.poll_sel, s.poll_only, s.obs_src, s.module, s.filter, s.sent, s.recv, s.applied, s.dropped)
  p.eventLog = table.concat(self.lines, "\n")
end

-- ---------------------------------------------------------------------------------------------- reading LrC

function M:uuid(photo)
  local id = photo.localIdentifier
  local u = self.uuids[id]
  if not u then
    u = photo:getRawMetadata("uuid")
    self.uuids[id] = u
  end
  return u
end

local function describe_source(catalog, s)
  if type(s) == "string" then
    if s == catalog.kAllPhotos then return { kind = "all", key = "all", name = "All Photographs" } end
    if s == catalog.kQuickCollectionIdentifier then
      return { kind = "quickCollection", key = s, name = "Quick Collection" }
    end
    return { kind = s, key = s, name = s }
  end
  local ok, ty = pcall(function() return s:type() end)
  if not ok then return nil end
  if ty == "LrFolder" then
    return { kind = "folder", key = Source.folder_key(s:getPath()), name = s:getName() }
  elseif ty == "LrCollection" or ty == "LrPublishedCollection" then
    local key = Source.collection_key(catalog:getPath(), s.localIdentifier)
    return { kind = "collection", key = key, name = s:getName() }
  end
  return { kind = ty, key = tostring(s.localIdentifier), name = pcall(s.getName, s) and s:getName() or ty }
end

local current_source -- defined below

-- The current navigation state as a snapshot, or nil + a message.
function M:read_state()
  local catalog = LrApplication.activeCatalog()
  local state = { module = LrApplicationView.getCurrentModuleName(), selected = {} }
  local active = catalog:getTargetPhoto()
  if active then
    state.active = self:uuid(active)
    local targets = catalog:getTargetPhotos() or {}
    for i, p in ipairs(targets) do
      if i > MAX_UUIDS then state.truncated = #targets; break end
      state.selected[#state.selected + 1] = self:uuid(p)
    end
    if #targets == 0 then state.selected[1] = state.active end
  end
  state.source = current_source(catalog)
  return state
end

current_source = function(catalog)
  local sources = catalog:getActiveSources() or {}
  if sources[1] == nil then return nil end
  local d = describe_source(catalog, sources[1])
  if d and #sources > 1 then d.name = d.name .. " (+" .. (#sources - 1) .. ")" end
  return d
end

-- Make `src` the active source. Returns a short note for the log ("ok", "not found", "unsupported kind"...).
local function apply_source(catalog, src)
  if Source.same(src, current_source(catalog)) then return "same" end
  if src.kind == "all" then
    catalog:setActiveSources(catalog.kAllPhotos)
    return "ok"
  elseif src.kind == "folder" then
    local folder = catalog:getFolderByPath(src.key)
    if not folder then return "folder not found" end
    catalog:setActiveSources({ folder })
    return "ok"
  elseif src.kind == "collection" then
    local id = Source.collection_id(src.key)
    local coll = id and catalog:getCollectionByLocalIdentifier(id)
    if not coll then return "collection not found" end
    catalog:setActiveSources({ coll })
    return "ok"
  end
  return "unsupported kind " .. tostring(src.kind)
end

-- ---------------------------------------------------------------------------------------------- evaluating

function M:wants_send()
  local m = self.props.mode
  return m == "send" or m == "both"
end

function M:wants_receive()
  local m = self.props.mode
  return m == "receive" or m == "both"
end

-- Read the state, log what changed, and send it on if this mode sends.
-- `via` is "sel-observer", "src-observer" or "poll".
function M:evaluate(via)
  if self.stopped then return end
  if self.busy then self.again = via; return end
  self.busy = true
  local ok, err = LrTasks.pcall(function()
    local state, why = self:read_state()
    if not state then self:log("read-failed", { why = why }); return end
    local changes = Snapshot.changes(self.observed, state)
    if self.observed == nil or #changes > 0 then
      local hinted = self.hint
      self.hint = false
      local sel_changed = false
      for _, c in ipairs(changes) do
        if c == "active" or c == "selected" then sel_changed = true end
      end
      if via == "poll" and self.observed ~= nil and sel_changed then
        self.stats.poll_sel = self.stats.poll_sel + 1
        if not hinted then self.stats.poll_only = self.stats.poll_only + 1 end
      end
      self:log("state", { via = via, changes = table.concat(changes, ","), module = state.module,
        active = state.active and state.active:sub(1, 8) or "-", n = #state.selected,
        src = state.source and state.source.name or "-", hinted = tostring(hinted) })
      self.observed = state
    end
    if self:wants_send() and self.transport then
      local snap, held = self.sync:local_state(state)
      if snap then
        snap.ts = now()
        local okj, line = pcall(Json.encode, snap)
        if okj then
          self.transport.send(line)
          self.stats.sent = self.stats.sent + 1
          self:log("send", { seq = snap.seq, module = snap.module, n = #snap.selected })
        end
      elseif held == "quiet" then
        self.again = "held"
      end
    end
  end)
  self.busy = false
  if not ok then self:log("evaluate-error", { err = tostring(err) }) end
  if self.again and not self.stopped then
    local v = self.again
    self.again = nil
    if v ~= "held" then self:evaluate(v) end
  end
end

function M:on_selection_observer()
  self.stats.obs_sel = self.stats.obs_sel + 1
  self.hint = true
  self:log("observer", { which = "selection" })
  LrTasks.startAsyncTask(function() self:evaluate("sel-observer") end)
end

function M:on_source_observer()
  self.stats.obs_src = self.stats.obs_src + 1
  self:log("observer", { which = "source" })
  LrTasks.startAsyncTask(function() self:evaluate("src-observer") end)
end

-- One pass of the poll loop (every 0.1 s): module every pass, the library filter every 5th, selection every pass.
function M:tick()
  self.tick_n = self.tick_n + 1
  local mod = LrApplicationView.getCurrentModuleName()
  if self.last_module ~= nil and mod ~= self.last_module then
    self.stats.module = self.stats.module + 1
    self:log("module", { from = self.last_module, to = mod })
  end
  self.last_module = mod
  if self.tick_n % 5 == 0 then
    local ok, key = pcall(function() return Json.encode(LrApplication.activeCatalog():getCurrentViewFilter()) end)
    if ok and self.last_filter ~= nil and key ~= self.last_filter then
      self.stats.filter = self.stats.filter + 1
      self:log("filter", { bytes = #key, text = key:match('"searchString":"([^"]*)"') or "-" })
    end
    if ok then self.last_filter = key end
  end
  if self.transport then self.transport.poll() end
  self:evaluate("poll")
end

-- ---------------------------------------------------------------------------------------------- applying

function M:on_line(line)
  self.stats.recv = self.stats.recv + 1
  local snap, err = Json.decode(line)
  if type(snap) ~= "table" then
    self.stats.dropped = self.stats.dropped + 1
    self:log("recv-bad", { err = tostring(err), bytes = #line })
    return
  end
  local lat = type(snap.ts) == "number" and string.format("%.0f", (now() - snap.ts) * 1000) or "?"
  self:log("recv", { seq = snap.seq, origin = snap.origin, module = snap.module, lat_ms = lat })
  if not self:wants_receive() then return end
  local state = self.sync:remote(snap)
  if not state then
    self.stats.dropped = self.stats.dropped + 1
    self:log("recv-dropped", { seq = snap.seq })
    return
  end
  LrTasks.startAsyncTask(function() self:apply(state, snap.ts) end)
end

function M:apply(state, sent_ts)
  local ok, err = LrTasks.pcall(function()
    self.sync:applied(state)
    local catalog = LrApplication.activeCatalog()
    local done = {}
    if state.module and state.module ~= LrApplicationView.getCurrentModuleName() then
      LrApplicationView.switchToModule(state.module)
      LrTasks.sleep(0.05)
      done[#done + 1] = "module"
    end
    if state.source and (state.module == nil or state.module == "library") then
      local note = apply_source(catalog, state.source)
      done[#done + 1] = "source:" .. note:gsub(" ", "_")
      if note == "ok" then LrTasks.sleep(0.1) end
    end
    local photos, missing = {}, 0
    for _, u in ipairs(state.selected) do
      local p = catalog:findPhotoByUuid(u)
      if p then photos[#photos + 1] = p; self.uuids[p.localIdentifier] = u else missing = missing + 1 end
    end
    local active = state.active and catalog:findPhotoByUuid(state.active) or photos[1]
    if active then
      local others = {}
      for _, p in ipairs(photos) do if p ~= active then others[#others + 1] = p end end
      catalog:setSelectedPhotos(active, others)
      done[#done + 1] = "selection"
    end
    if state.view and (state.module == nil or state.module == "library") then
      LrApplicationView.showView(state.view)
      done[#done + 1] = "view"
    end
    -- Record what LrC really ended up showing: a part that didn't take (a folder LrC can't find) is ours to keep, not
    -- a user action to report back to the leader.
    LrTasks.sleep(0.2)
    local actual = self:read_state()
    if actual then
      self.sync:applied(actual)
      self.observed = actual
      local diff = Snapshot.changes(state, actual)
      if #diff > 0 then done[#done + 1] = "MISMATCH:" .. table.concat(diff, "+") end
    end
    self.stats.applied = self.stats.applied + 1
    self:log("applied", { did = table.concat(done, "+"), missing = missing,
      lat_ms = sent_ts and string.format("%.0f", (now() - sent_ts) * 1000) or "?" })
  end)
  if not ok then self:log("apply-error", { err = tostring(err) }) end
end

-- ---------------------------------------------------------------------------------------------- transport

function M:open_transport()
  self:close_transport()
  local kind = self.props.transport
  if self.props.mode == "observe" then
    self:refresh()
    return
  end
  if kind == "exec" and self.props.mode ~= "send" then
    self.props.mode = "send"
    self:log("note", { text = "exec transport can only send; mode set to send" })
  end
  local ok, tr = LrTasks.pcall(Transport.open, kind, {
    context = self.context, log = function(ev, f) self:log(ev, f) end,
    on_line = function(line) self:on_line(line) end,
    clock = now, spool_dir = self.cfg.spool_dir, python = self.cfg.python, bridge = self.cfg.bridge,
    cf_port = self.cfg.cf_port, token_file = self.cfg.token_file, index = self.cfg.index,
  })
  if ok then
    self.transport = tr
  else
    self:log("transport-failed", { kind = kind, err = tostring(tr) })
  end
  self:refresh()
end

function M:close_transport()
  if self.transport then
    self.transport.close()
    self.transport = nil
  end
end

function M:stop()
  self.stopped = true
  self:close_transport()
end

return M
