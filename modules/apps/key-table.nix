# nix run .#key-table -- <file>, from the repository root: writes the page of
# which key opens what to the file; `just secrets keys`.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.key-table = {
        type = "app";
        program = lib.getExe config.packages.key-table;
        meta.description = "Write the page of which key opens what and which key signs or signs in";
      };
    };
}
