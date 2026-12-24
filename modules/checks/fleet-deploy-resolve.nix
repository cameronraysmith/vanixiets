# checks.x86_64-linux.fleet-deploy-resolve: the forced command's real resolve
# (pkgs/by-name/fleet-deploy-request, `--resolve`) against a fixture flake,
# the regulator for F80.
#
# The fixture's machine toplevel is its own source path, `${self}`, so it
# changes with whatever the flake reference copies. Its source is committed
# to a repository, mirrored to a bare repository and checked out as a
# detached worktree, the layout the deployer uses, whose `.git` is a file.
# The check requires:
# - the resolved toplevel equals a `git+file` evaluation of the original
#   repository at the commit, which is what nixbot builds;
# - a `path:` evaluation of the worktree differs, so the fixture is
#   sensitive to `.git` and the first clause is not vacuous;
# - a mutant of the request command resolving through `path:` gets the other
#   path, and is rejected;
# - a flake in a directory resolves as a `git+file` evaluation with that
#   directory does, not as the one at the top, which a mutant without the
#   directory resolves.
# Nix runs inside the build against a store under $TMPDIR; the fixture has no
# inputs, so nothing is fetched.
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
        fleet-deploy-resolve.class = "small";
      };
      checks.fleet-deploy-resolve =
        pkgs.runCommand "fleet-deploy-resolve"
          {
            nativeBuildInputs = [
              self'.packages.fleet-deploy-request
              pkgs.git
              pkgs.nix
              pkgs.jq
              pkgs.python3
            ];
            PYTHONPATH = self'.packages.advance-deploy.branchModule;
            source = ../../pkgs/by-name/fleet-deploy-request/fleet_deploy_request.py;
          }
          ''
            set -euo pipefail
            export HOME=$TMPDIR
            export NIX_REMOTE="local?root=$TMPDIR/nix"
            export NIX_CONFIG="experimental-features = nix-command flakes"
            git config --global user.email check@example.invalid
            git config --global user.name check
            git config --global init.defaultBranch main
            git config --global safe.directory '*'

            mkdir src && cd src
            cat > flake.nix <<'EOF'
            {
              outputs = { self }: {
                nixosConfigurations.m.config.system.build.toplevel.outPath = "''${self}";
                clan.inventory.machines.m.deploy.targetHost = "root@m";
              };
            }
            EOF
            mkdir -p fleet/flake
            sed 's|"''${self}"|"''${self}/in-directory"|' flake.nix > fleet/flake/flake.nix
            git init -q && git add . && git commit -q -m fixture
            commit=$(git rev-parse HEAD)
            src=$PWD
            git clone -q --bare . "$TMPDIR/mirror.git"
            git --git-dir="$TMPDIR/mirror.git" worktree add -q --detach "$TMPDIR/tree" "$commit"
            test -f "$TMPDIR/tree/.git"
            cd "$TMPDIR"

            attr='#nixosConfigurations.m.config.system.build.toplevel.outPath'
            want=$(nix eval --raw "git+file://$src?rev=$commit$attr")
            viaPath=$(nix eval --raw "path:$TMPDIR/tree$attr")
            echo "git+file of the repository: $want"
            echo "path: of the worktree:      $viaPath"
            [ "$want" != "$viaPath" ] || { echo "the fixture is not sensitive to .git; the check would be vacuous"; exit 1; }

            got=$(fleet-deploy-request --resolve "$TMPDIR/tree" . nixos m | jq -r .closure)
            echo "fleet-deploy-request:       $got"
            [ "$got" = "$want" ] || { echo "the request command resolves $got, not what CI builds ($want)"; exit 1; }

            # Mutant: the resolve before F80, through path:.
            sed 's|return f"git+file://{tree}?rev={commit}" + .*|return f"path:{tree}"|' "$source" > mutant.py
            ! cmp -s "$source" mutant.py || { echo "the mutant did not change the flake reference"; exit 1; }
            mutant=$(python3 mutant.py --resolve "$TMPDIR/tree" . nixos m | jq -r .closure)
            echo "path: mutant:               $mutant"
            [ "$mutant" != "$want" ] || { echo "the path: mutant was not rejected"; exit 1; }
            echo "mutant 'path-resolve' rejected as expected"

            want=$(nix eval --raw "git+file://$src?rev=$commit&dir=fleet/flake$attr")
            case $want in */in-directory) ;; *) echo "the directory's flake gives $want"; exit 1 ;; esac
            got=$(fleet-deploy-request --resolve "$TMPDIR/tree" fleet/flake nixos m | jq -r .closure)
            [ "$got" = "$want" ] || { echo "the request command resolves $got in the directory, not $want"; exit 1; }
            sed 's|f"&dir={directory}"|""|' "$source" > mutant.py
            ! cmp -s "$source" mutant.py || { echo "the mutant did not drop the directory"; exit 1; }
            mutant=$(python3 mutant.py --resolve "$TMPDIR/tree" fleet/flake nixos m | jq -r .closure)
            case $mutant in */in-directory) echo "the mutant without the directory was not rejected"; exit 1 ;; esac
            echo "mutant 'without-directory' rejected as expected"
            touch $out
          '';
    };
}
