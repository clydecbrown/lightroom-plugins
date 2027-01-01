return {
  LrSdkVersion = 15.3,
  LrSdkMinimumVersion = 6.0,
  LrToolkitIdentifier = "io.github.clydecbrown.lightroom.ccb-synchro-scroll",
  LrPluginName = LOC "$$$/SynchroScroll/PluginName=ccb Synchro Scroll",
  LrPluginInfoUrl = "https://github.com/clydecbrown/lightroom-plugins/tree/main/plugins/ccb-synchro-scroll",
  LrForceInitPlugin = true,
  LrInitPlugin = "Init.lua",
  LrPluginInfoProvider = "PluginInfoProvider.lua",
  LrShutdownPlugin = "Shutdown.lua",
  LrExportMenuItems = {
    { title = LOC "$$$/SynchroScroll/MenuSynch=Synch with Chromaforge or LightCraft...", file = "ShowFollow.lua" },
  },
  LrLibraryMenuItems = {
    { title = LOC "$$$/SynchroScroll/MenuSynch=Synch with Chromaforge or LightCraft...", file = "ShowFollow.lua" },
  },
  VERSION = { major = 0, minor = 2, revision = 0, display = "0.2.0" },
}
