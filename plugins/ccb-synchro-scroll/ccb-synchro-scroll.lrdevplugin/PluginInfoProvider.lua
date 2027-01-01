-- The section shown in the Plug-in Manager when this plug-in is selected: what it does, whether it is running and where
-- to configure it, the licence and a link to the documentation.
local LrHttp = import "LrHttp"
local LrView = import "LrView"
local About = require "About"
local Follow = require "Follow"

return {
  sectionsForTopOfDialog = function(_, _)
    local f = LrView.osFactory()
    local state = Follow.state.running and "Synch is on." or "Synch is off."
    return {
      {
        title = "Synch with Chromaforge or LightCraft",
        f:row {
          spacing = f:control_spacing(),
          f:picture { value = _PLUGIN:resourceId("logo.png"), width = 128, height = 128 },
          f:column {
            spacing = f:control_spacing(),
            f:static_text { title = About.SUMMARY, width = 480, height_in_lines = 2 },
            f:static_text {
              title = state .. "\nOpen Plug-in Extras > Synch with Chromaforge or LightCraft\226\128\166 "
                .. "to configure the plug-in.",
              width = 480, height_in_lines = 2,
            },
            f:row {
              f:push_button { title = "Documentation", action = function() LrHttp.openUrlInBrowser(About.DOCS) end },
              f:static_text { title = "Free software, GPL-3.0-or-later" },
            },
          },
        },
      },
    }
  end,
}
