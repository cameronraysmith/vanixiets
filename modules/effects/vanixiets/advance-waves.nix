# advance-waves-effect: an App token narrowed to contents write, then
# pkgs/by-name/advance-waves over the observations in the file its argv names
# ("-" for stdin). An effect in ./effects.nix may run it only behind a step
# that reads the observations from the telemetry store, with the rulesets on
# deploy and deploy-wave-* in place; while the signer is null every run
# refuses. flake.lib.advanceWavesConfigOf renders what the program reads, for
# the converging hosts given, so the rehearsal can wait for fixture hosts.
{ config, lib, ... }:
let
  inherit (config.flake.lib.fleetConvergence)
    signer
    allowedSignersLine
    waves
    branchOf
    enrolled
    observeOnly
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
in
{
  flake.lib.advanceWavesConfigOf = configOf;

  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      allowedSigners = pkgs.writeText "deploy-allowed-signers" (
        lib.optionalString (signer != null) (allowedSignersLine signer + "\n")
      );
      wavesConfig = pkgs.writeText "advance-waves.json" (
        builtins.toJSON (configOf (lib.subtractLists observeOnly enrolled))
      );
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
                allowed_signers=${allowedSigners}
                waves_config=${wavesConfig}
                ${builtins.readFile ./github-app-token.sh}
                ${builtins.readFile ./advance-waves.sh}
              '';
            }
          );
        };
      };
    };
}
