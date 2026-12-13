-- Runs when LrC loads the plug-in: resume "Follow Chromaforge" if it was left on.
local LrPrefs = import "LrPrefs"
local Follow = require "Follow"
local Prefs = require "Prefs"

local prefs = Prefs.new(LrPrefs.prefsForPlugin())
if prefs:enabled() then Follow.start(prefs:direction(), prefs:last_port()) end
