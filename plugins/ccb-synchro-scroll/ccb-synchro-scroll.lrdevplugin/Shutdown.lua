-- Runs when LrC unloads or reloads the plug-in: stop following and let go of the sockets.
local Follow = require "Follow"

Follow.stop()
