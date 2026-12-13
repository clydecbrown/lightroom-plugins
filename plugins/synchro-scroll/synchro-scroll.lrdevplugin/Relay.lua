-- Keeps tools/relay.sh running: the command line, and a supervisor loop with backoff. Plain Lua 5.1; the shell
-- (LrTasks.execute, LrTasks.sleep, LrDate) is passed in so it can be tested.
--
--   Relay.supervise { command = ..., run = function(command) -> status, clock = fn, sleep = fn(seconds),
--                     stopped = fn -> bool, log = fn(what, fields) }
--
-- `run` blocks until the relay exits (LrTasks.execute does). The relay ends by itself when any of its connections
-- closes, so stopping is: close LrC's sockets, then `stopped()` turns true and the loop ends after the run returns.
local M = {}

local GOOD_RUN = 10 -- seconds: a relay that lived this long was working, so the next failure starts the backoff over

-- The token goes in the environment, not the arguments (`ps` shows those to everyone); only letters and digits stay.
function M.command(script, send_port, recv_port, cf_port, token)
  local quoted = "'" .. tostring(script):gsub("'", "'\\''") .. "'"
  local safe = tostring(token):gsub("[^%w]", "")
  return string.format("SYNCHRO_TOKEN='%s' /bin/bash %s %d %d %d", safe, quoted, send_port, recv_port, cf_port)
end

function M.backoff(failures)
  if failures <= 1 then return 1 end
  if failures == 2 then return 2 end
  return 5
end

function M.supervise(o)
  local failures, run = 0, 0
  while not o.stopped() do
    run = run + 1
    local t0 = o.clock()
    local status = o.run(o.command)
    local secs = o.clock() - t0
    o.log("relay-exit", { status = status, secs = secs, run = run })
    if secs >= GOOD_RUN then failures = 0 end
    failures = failures + 1
    local wait = M.backoff(failures)
    o.log("relay-wait", { secs = wait })
    local waited = 0
    while waited < wait and not o.stopped() do
      o.sleep(0.1)
      waited = waited + 0.1
    end
  end
end

return M
