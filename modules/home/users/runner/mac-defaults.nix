{ config, lib, ... }:
{
  # The default Dock without google-chrome, which stibnite does not install.
  flake.users.runner.macDefaults.dockApps =
    lib.remove "google-chrome" config.flake.lib.macDockDefaultApps;
}
