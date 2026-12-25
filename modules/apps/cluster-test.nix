# nix run .#cluster-test -- test local
_: {
  perSystem =
    { config, lib, ... }:
    {
      apps.cluster-test = {
        type = "app";
        program = lib.getExe config.packages.cluster-test;
        inherit (config.packages.cluster-test) meta;
      };
    };
}
