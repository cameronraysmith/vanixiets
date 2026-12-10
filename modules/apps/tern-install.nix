# nix run .#tern-install -- <host> <archive>
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.tern-install = {
        type = "app";
        program = lib.getExe config.packages.tern-install;
        meta.description = "Realise the pinned Tern on one host from a hand-downloaded archive and point /nix/var/nix/profiles/tern at it";
      };
    };
}
