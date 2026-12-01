# Every attached home on a Mac imports mac-defaults
# (system/home-manager-integration.nix maps flake.darwinHomeParts).
{
  flake.darwinHomeParts = [ "mac-defaults" ];
}
