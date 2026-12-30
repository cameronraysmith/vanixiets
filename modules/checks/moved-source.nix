# flake.lib.movedSource: what renders from the source setting
# (flake.lib.fleetConvergence.source) when that one value is another: a
# repository that refuses an anonymous read (the package private-forge serves it)
# and holds the flake in a directory.
# `convergence` and `deployer` are flake.lib.fleetConvergence and
# flake.lib.fleetDeployer then, and `config` the flake-parts configuration to
# import another reader's module with.
{
  config,
  lib,
  withSystem,
  ...
}:
{
  flake.lib.movedSource =
    {
      address ? "http://127.0.0.1:8177/forge.git",
      credential ? "/fixture/token",
    }:
    let
      source = {
        inherit address credential;
        directory = "fleet/flake";
      };
      withLib =
        changed:
        config
        // {
          flake = config.flake // {
            lib = config.flake.lib // changed;
          };
        };
      convergence =
        (import ../lib/fleet-convergence.nix {
          config = withLib {
            fleetConvergence = config.flake.lib.fleetConvergence // {
              inherit source;
            };
          };
          inherit lib withSystem;
        }).flake.lib.fleetConvergence
        // {
          inherit source;
        };
      moved = withLib { fleetConvergence = convergence; };
    in
    {
      inherit source convergence;
      config = moved;
      deployer =
        (import ../lib/fleet-deployer.nix {
          config = moved;
          inherit lib;
        }).flake.lib.fleetDeployer;
    };
}
