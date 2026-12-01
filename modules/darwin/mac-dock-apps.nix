# A Mac installs the Homebrew casks of its attached people's Dock lists, read
# from their records (flake.lib.dockAppsOf), so a Dock never names an
# application its Mac lacks. Mac App Store providers are left to
# base-homebrew's masApps, which already holds every one the table names.
# It reads home-manager-integration.attachments, which exists only on a host
# that imports the darwin integration, as darwin-workstation does.
{ config, ... }:
let
  inherit (config.flake.lib) accountOf dockAppsOf macApplications;
in
{
  flake.modules.darwin.base-mac-dock-apps =
    { config, lib, ... }:
    {
      homebrew.casks = lib.concatMap (
        account:
        lib.concatMap (
          name:
          let
            provider = macApplications.${name}.provider;
          in
          lib.optional (provider ? cask) provider.cask
        ) (dockAppsOf (accountOf account))
      ) (lib.attrNames config.home-manager-integration.attachments);
    };
}
