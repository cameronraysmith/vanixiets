# flake.lib.convergingHost: a minimal NixOS host that converges, built from
# flake.modules.nixos.fleet-convergence, for the checks that judge its settings
# and run its programs. No fleet host is evaluated.
{
  self,
  inputs,
  withSystem,
  ...
}:
{
  flake.lib.convergingHost =
    {
      module ? self.modules.nixos.fleet-convergence,
      signers ? [
        "sk-ssh-ed25519@openssh.com AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tFixtureSteering fixture steering"
      ],
    }:
    rec {
      inherit
        (inputs.nixpkgs.lib.nixosSystem {
          modules = [
            module
            self.modules.nixos.nix-eval-lock
            {
              vanixiets.fleetConvergence = {
                enrolled = true;
                inherit signers;
              };
              nixpkgs.pkgs = withSystem "x86_64-linux" ({ fleetPkgs, ... }: fleetPkgs);
              boot.isContainer = true;
              system.stateVersion = "25.11";
              networking.hostName = "pyrite";
            }
            # Stands in for sops-nix.
            (
              { lib, ... }:
              {
                options.sops.age.keyFile = lib.mkOption { default = "/fixture/key.txt"; };
              }
            )
          ];
        })
        config
        ;

      # The PATH its configuration gives a unit.
      pathOf = unit: config.systemd.services.${unit}.environment.PATH;

      # Bash for a check's builder. unit_path <dir> <PATH>: <dir> gets the programs
      # PATH finds, and no other, so a program run with <dir> as its PATH misses
      # what it would miss in the unit. A program that also is in $TMPDIR/bin is
      # that stand-in, itself run with the builder's PATH.
      unitPath = ''
        unit_path() {
          mkdir -p "$1"
          local dirs dir program name
          IFS=: read -ra dirs <<<"$2"
          for dir in "''${dirs[@]}"; do
            for program in "$dir"/*; do
              name=''${program##*/}
              if [ ! -x "$program" ] || [ -e "$1/$name" ]; then continue; fi
              if [ -e "$TMPDIR/bin/$name" ]; then
                printf '#!%s\nPATH=%q exec %q "$@"\n' "$SHELL" "$PATH" "$TMPDIR/bin/$name" >"$1/$name"
                chmod +x "$1/$name"
              else
                ln -s "$program" "$1/$name"
              fi
            done
          done
        }
      '';
    };
}
