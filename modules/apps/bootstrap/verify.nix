# Flake app: verify the host's nix + flakes + direnv + devShell setup.
#
# Chicken-and-egg note: Mirrors scripts/bootstrap/verify.sh, which
# `make verify` runs. That script is callable from a nix-free shell (plain
# bash). This flake-app version assumes nix is already installed
# (since `nix run` requires nix); it exists so scripted contexts (CI,
# post-bootstrap sanity checks, nixbot effects) can invoke the audit
# without depending on GNU make being on PATH.
#
# Read-only.
{ ... }:
{
  perSystem =
    { pkgs, lib, ... }:
    {
      apps.verify = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "verify";
            runtimeInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.gnugrep
              pkgs.nix
            ];
            text = builtins.readFile ./verify.sh;
          }
        );
      };
    };
}
