return {
  LrSdkVersion = 15.3,
  LrSdkMinimumVersion = 15.0,
  LrToolkitIdentifier = "io.github.clydecbrown.lightroom.synchro-scroll",
  LrPluginName = LOC "$$$/SynchroScroll/PluginName=ccb: Synchro Scroll",
  LrPluginInfoUrl = "https://github.com/clydecbrown/lightroom-plugins/tree/main/plugins/synchro-scroll",
  LrForceInitPlugin = true,
  LrInitPlugin = "Init.lua",
  LrShutdownPlugin = "Shutdown.lua",
  LrExportMenuItems = {
    { title = LOC "$$$/SynchroScroll/MenuToggle=Follow Chromaforge: switch on or off", file = "ToggleFollow.lua" },
    { title = LOC "$$$/SynchroScroll/MenuFollow=Follow Chromaforge window...", file = "ShowFollow.lua" },
    { title = LOC "$$$/SynchroScroll/Menu=Synchro Scroll probe...", file = "ShowProbe.lua" },
    { title = LOC "$$$/SynchroScroll/MenuSpike=Synchro Scroll T-002 spikes...", file = "Spike.lua" },
  },
  LrLibraryMenuItems = {
    { title = LOC "$$$/SynchroScroll/MenuToggle=Follow Chromaforge: switch on or off", file = "ToggleFollow.lua" },
    { title = LOC "$$$/SynchroScroll/MenuFollow=Follow Chromaforge window...", file = "ShowFollow.lua" },
    { title = LOC "$$$/SynchroScroll/Menu=Synchro Scroll probe...", file = "ShowProbe.lua" },
    { title = LOC "$$$/SynchroScroll/MenuSpike=Synchro Scroll T-002 spikes...", file = "Spike.lua" },
  },
  VERSION = { major = 0, minor = 1, revision = 0, build = 0 },
}
