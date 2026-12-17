-- The section shown in the Plug-in Manager when this plug-in is selected: what it does, how to set it up, whether it is
-- running, the licence and a link to the documentation.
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
        title = "Synch with Chromaforge",
        f:column {
          spacing = f:control_spacing(),
          f:static_text { title = About.help(), width = 480, height_in_lines = 10 },
          f:static_text {
            title = state .. " Choose Plug-in Extras \226\150\184 Synch with Chromaforge\226\128\166 to change it.",
            width = 480, height_in_lines = 2,
          },
          f:row {
            f:push_button { title = "Documentation", action = function() LrHttp.openUrlInBrowser(About.DOCS) end },
            f:static_text { title = "Free software, GPL-3.0-or-later" },
          },
        },
      },
    }
  end,
}
