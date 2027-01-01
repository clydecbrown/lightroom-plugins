-- Keeps LrC in step with several apps at once, with LrC in the middle. Each app has its own Follower. A change in one
-- app is applied to LrC; the other Followers then see LrC change and pass it on. Plain Lua 5.1.
--
--   local hub = Hub.new({ { follower = f, up = fn -> bool }, ... }, { protect = pcall, on_error = fn(err) })
--   hub:tick(wake)    one pass over the apps that are up
--
-- So that the second app isn't kept waiting, a change is also sent on to it as soon as LrC has been told. While LrC
-- settles, only the first app's Follower runs: another one would pass on a half-applied state. LrC can't report grid or
-- loupe, so a view that came from one app is handed to the others directly.
local M = {}
M.__index = M

function M.new(peers, o)
  o = o or {}
  return setmetatable({ peers = peers, protect = o.protect or pcall, on_error = o.on_error or error }, M)
end

-- Whether a link meant for `want` has reached some other app: its sign-in answered as another one, or LightCraft's
-- link, which needs no token, was asked for one.
function M.wrong_app(want, state, app)
  if state == "ready" then return app ~= want end
  return state == "refused" and want == "LightCraft"
end

local function run(self, fn)
  local ok, err = self.protect(fn)
  if not ok then self.on_error(err) end
end

local function others(self, from, fn)
  for _, peer in ipairs(self.peers) do
    if peer ~= from and peer.up() then run(self, function() fn(peer.follower) end) end
  end
end

-- One Follower's pass, then whatever it just brought into LrC goes straight on to the other apps.
local function tick(self, peer, wake)
  local f = peer.follower
  run(self, function() f:tick(wake) end)
  local state, view = f.forward, f.view_changed
  f.forward, f.view_changed = nil, nil
  if state then others(self, peer, function(o) o:send_on(state) end) end
  if view then others(self, peer, function(o) o:show_view(view) end) end
end

function M:tick(wake)
  for _, peer in ipairs(self.peers) do
    if peer.follower.settle and peer.up() then return tick(self, peer, wake) end
  end
  for _, peer in ipairs(self.peers) do
    if peer.up() then
      tick(self, peer, wake)
      if peer.follower.settle then return end
    end
  end
end

return M
