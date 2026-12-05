# nix run .#record-kernel-module-sources -- [repository root, default .]
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.record-kernel-module-sources = {
        type = "app";
        program = lib.getExe config.packages.record-kernel-module-sources;
        meta.description = "Record the kernel sources pyrite's out-of-tree modules were revalidated against";
      };
    };
}
