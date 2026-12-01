# Finder. The path bar's stored key is ShowPathbar; home-manager's typed
# ShowPathBar names a different key.
{
  flake.modules.homeManager.mac-defaults =
    { lib, ... }:
    {
      targets.darwin.defaults."com.apple.finder" = lib.mapAttrs (_: lib.mkDefault) {
        _FXShowPosixPathInTitle = false;
        _FXSortFoldersFirst = false;
        AppleShowAllExtensions = true;
        AppleShowAllFiles = false;
        CreateDesktop = true;
        FXDefaultSearchScope = "SCcf"; # Search current folder
        FXEnableExtensionChangeWarning = false;
        FXPreferredViewStyle = "Nlsv"; # List view
        QuitMenuItem = false;
        ShowPathbar = true;
        ShowStatusBar = false;
      };
    };
}
