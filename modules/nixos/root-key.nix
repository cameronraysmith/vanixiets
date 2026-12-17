# The smart-card daemon on a NixOS host where an account holds a root key's
# YubiKey (rootKey on its attachment, lib/host-users.nix): age-plugin-yubikey
# reaches the key only through pcscd outside macOS. With polkit on, the
# module's package is the polkit build, whose policy allows active local
# sessions and refuses the rest.
{ config, ... }:
let
  inherit (config.flake.lib) hosts;
in
{
  flake.modules.nixos.base-root-key =
    { config, lib, ... }:
    let
      users = (hosts.${config.networking.hostName} or { users = { }; }).users;
    in
    {
      services.pcscd.enable = lib.mkIf (lib.any (a: a.rootKey != null) (lib.attrValues users)) true;
    };
}
