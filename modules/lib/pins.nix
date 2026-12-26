# flake.lib.pins: the package pin type and helper of lib/_pins.nix. Packages
# under pkgs/by-name import lib/_pins.nix directly, since callPackage gives
# them no flake arguments.
{ lib, ... }:
{
  flake.lib.pins = import ./_pins.nix { inherit lib; };
}
