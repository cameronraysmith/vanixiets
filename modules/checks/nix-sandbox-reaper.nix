# checks.x86_64-linux.nix-sandbox-reaper: nix-sandbox-reaper run over a builds
# directory against a stand-in /proc (nix-sandbox-reaper/cases.sh). Past the
# age floor, a directory whose pid no process or a non-Nix command name holds
# is removed; one held by nix-daemon (even started after it by the clock), by
# a wrapped Nix program, or named outside nix-<pid>-<n>, a file and a symlink
# are kept. Names with spaces and parentheses parse, and two instances at once
# both succeed. One system: the program reads Linux's /proc layout.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        nix-sandbox-reaper = {
          class = "medium";
          measured = false;
        };
      };
      checks.nix-sandbox-reaper = pkgs.runCommand "nix-sandbox-reaper" { } ''
        bash ${./nix-sandbox-reaper/cases.sh} ${lib.getExe self'.packages.nix-sandbox-reaper}
        touch $out
      '';
    };
}
