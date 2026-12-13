-- What wakes the Follow loop: the 10 Hz poll, or an LrC observer ("nudge") that should make it look right away. Keeping
-- this out of the SDK shell makes the bookkeeping testable: a nudge that arrives while the loop is busy or while it is
-- waiting is never lost, and the wake that is reported is the one that really ended the wait. Plain Lua 5.1.
local M = {}
M.__index = M

function M.new(clock)
  return setmetatable({ clock = clock, nudged_at = nil, last_tick = nil }, M)
end

function M:nudge()
  if not self.nudged_at then self.nudged_at = self.clock() end
end

-- Waits up to `interval` seconds (in 10 ms slices of `sleep`) or until nudged or stopped. Returns
-- { kind = "nudge"|"poll", since = seconds }: for a nudge, how long ago it was raised; for a poll, how long since the
-- previous tick (so an upper bound on how long a change may have waited).
function M:wait(sleep, interval, stopped)
  local waited = 0
  while waited < interval and not self.nudged_at and not stopped() do
    sleep(0.01)
    waited = waited + 0.01
  end
  local now = self.clock()
  local wake
  if self.nudged_at then
    wake = { kind = "nudge", since = now - self.nudged_at }
    self.nudged_at = nil
  else
    wake = { kind = "poll", since = self.last_tick and (now - self.last_tick) or 0 }
  end
  self.last_tick = now
  return wake
end

return M
