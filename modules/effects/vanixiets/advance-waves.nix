# advance-waves-effect: an App token narrowed to contents write, then
# pkgs/by-name/advance-waves over the observations
# fleet-converge-observations.service writes on magnetite into a directory
# nixbot binds read-only into every effect's sandbox. With no signers
# every run refuses. flake.lib.advanceWavesConfigOf renders what the
# program reads, for the converging hosts given, so the rehearsal can wait
# for fixture hosts; flake.lib.advanceWavesConfig is the fleet's.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence)
    signers
    allowedSignersText
    waves
    branchOf
    enrolled
    observeOnly
    source
    sourceSlug
    ;
  configOf = converging: {
    waves = lib.imap1 (k: hosts: {
      branch = branchOf k;
      inherit hosts;
    }) waves;
    inherit converging;
    soakSeconds = 7200;
    silentSeconds = 86400;
    maxAgeSeconds = 1800;
    clockSkewSeconds = 60;
  };
  fleetConfig = configOf (lib.subtractLists observeOnly enrolled);
  observationsFile = config.flake.lib.fleetConvergeObservations.file;
in
{
  flake.lib.advanceWavesConfigOf = configOf;
  flake.lib.advanceWavesConfig = fleetConfig;

  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      allowedSigners = pkgs.writeText "deploy-allowed-signers" (allowedSignersText signers);
      wavesConfig = pkgs.writeText "advance-waves.json" (builtins.toJSON fleetConfig);
    in
    {
      apps = lib.optionalAttrs (system == "x86_64-linux") {
        advance-waves-effect = {
          type = "app";
          program = lib.getExe (
            pkgs.writeShellApplication {
              name = "advance-waves-effect";
              runtimeInputs = [
                # Reached through config.packages: the perSystem pkgs does
                # not carry the pkgs/by-name overlay.
                config.packages.advance-waves
                pkgs.curl
                pkgs.jq
                pkgs.gh-token
                pkgs.coreutils
              ];
              text = ''
                remote=${lib.escapeShellArg source.address}
                slug=${lib.escapeShellArg sourceSlug}
                allowed_signers=${allowedSigners}
                waves_config=${wavesConfig}
                observations=${observationsFile}
                ${builtins.readFile ./github-app-token.sh}
                ${builtins.readFile ./advance-waves.sh}
              '';
            }
          );
        };
      };
    };
}
