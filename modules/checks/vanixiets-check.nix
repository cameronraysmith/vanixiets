# checks.x86_64-linux.vanixiets-check: pkgs/by-name/vanixiets-check run as built,
# with recording stubs for nix and nix-fast-build (through .override) and for the
# host's nix-eval-jobs (on PATH), against the fixtures in ./vanixiets-check:
#
# - fast: the native system evaluates locally with the PATH's nix-eval-jobs,
#   naming it iets when nix-eval-jobs-stock is beside it. Any other system goes
#   to the remote with that remote's flags. The arguments nom and push map to
#   their flags, and an unknown remote or nom fails before anything runs;
# - ifd: each system's clean result is counted, a failed attribute is reported
#   with the last `error:` line of its error, an evaluator exit without a failed
#   attribute is reported, and any of the two fails the run;
# - uncached and uncached-machine: the dry run is summarised, a host's class picks
#   its configuration, and an unknown or non-system host fails with the host list;
# - identity: rev resolves to a full commit id from which both oracles are run.
#   Evaluators, workers and systems map to the arguments of the first oracle,
#   nix-eval-jobs-identity. The second, nix-classic-identity, gets only the rev,
#   and runs even when the first fails. A commit not in the repository fails
#   before either runs. A jj checkout requires rev where a git clone defaults it
#   to HEAD;
# - flake: nix flake check.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      fixtures = ./vanixiets-check;
      nix = pkgs.writeShellScriptBin "nix" ''
        echo "nix $*" >>"$STUB_LOG"
        case "$*" in
          "eval --impure --raw --expr builtins.currentSystem") printf %s x86_64-linux ;;
          *concatStringsSep*) printf 'darwin: stibnite\nnixos: magnetite\n' ;;
          *"eval --raw .#lib.hosts --apply"*) printf %s "$STUB_CLASS" ;;
          "build "*" --dry-run") cat "$STUB_DRY_RUN" >&2 ;;
          *nix-eval-jobs-identity*) exit "''${STUB_IDENTITY_STATUS:-0}" ;;
        esac
      '';
      nix-fast-build = pkgs.writeShellScriptBin "nix-fast-build" ''
        echo "nix-fast-build $*" >>"$STUB_LOG"
      '';
      evaluator = pkgs.writeShellScriptBin "nix-eval-jobs" ''
        echo "nix-eval-jobs $*" >>"$STUB_LOG"
        while [ "$#" -gt 0 ]; do
          if [ "$1" = --flake ]; then system=''${2#.#checks.}; fi
          shift
        done
        cat "${fixtures}/ifd-$system.jsonl"
        if [ -f "${fixtures}/ifd-$system.status" ]; then exit "$(cat "${fixtures}/ifd-$system.status")"; fi
      '';
      ietsMarker = pkgs.writeShellScriptBin "nix-eval-jobs-stock" "exit 0";
      package = self'.packages.vanixiets-check.override { inherit nix nix-fast-build; };
      nej = "${evaluator}/bin/nix-eval-jobs";
      tail = "--option accept-flake-config true --skip-cached --flake";
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        vanixiets-check.class = "small";
      };
      checks.vanixiets-check =
        pkgs.runCommand "vanixiets-check"
          {
            nativeBuildInputs = [
              package
              evaluator
              pkgs.git
            ];
            passthru.meta.description = "vanixiets-check maps its arguments to nix-fast-build, nix-eval-jobs and the identity oracles, and extracts ifd errors";
          }
          ''
            failed=0

            # run <case> <status> <arguments...>: run vanixiets-check, keeping its
            # stdout, stderr and the stubs' log under $TMPDIR/<case>.
            run() {
              name=$1 want=$2
              shift 2
              dir=$TMPDIR/$name
              mkdir -p "$dir"
              export STUB_LOG=$dir/log
              : >"$STUB_LOG"
              status=0
              vanixiets-check "$@" >"$dir/out" 2>"$dir/err" || status=$?
              if [ "$status" != "$want" ]; then
                echo "FAIL $name: exit $status, expected $want"
                cat "$dir/err"
                failed=1
              fi
            }

            # expect <case> <out|err|log>: that file equals stdin.
            expect() {
              if ! diff -u --label expected --label "$1 $2" - "$TMPDIR/$1/$2"; then
                echo "FAIL $1 $2"
                failed=1
              fi
            }

            run fast-native 0 fast auto off "" magnetite
            expect fast-native log <<EOF
            nix eval --impure --raw --expr builtins.currentSystem
            nix-fast-build --no-nom --eval-workers 4 --nix-eval-jobs ${nej} ${tail} .#checks.x86_64-linux
            EOF
            expect fast-native err <<EOF
            check-fast: evaluating locally with stock (${nej})
            EOF

            PATH=${ietsMarker}/bin:$PATH run fast-native-iets 0 fast on off x86_64-linux pyrite
            expect fast-native-iets log <<EOF
            nix eval --impure --raw --expr builtins.currentSystem
            nix-fast-build --eval-workers 4 --nix-eval-jobs ${nej} ${tail} .#checks.x86_64-linux
            EOF
            expect fast-native-iets err <<EOF
            check-fast: evaluating locally with iets (${nej})
            EOF

            run fast-magnetite 0 fast off off aarch64-darwin magnetite
            expect fast-magnetite log <<EOF
            nix eval --impure --raw --expr builtins.currentSystem
            nix-fast-build --no-nom --remote magnetite.vanixiets.internal --eval-workers 4 --no-download --retries 2 ${tail} .#checks.aarch64-darwin
            EOF
            expect fast-magnetite err <<EOF
            check-fast: evaluating on magnetite with its nix-eval-jobs
            EOF

            run fast-pyrite-push 0 fast on on aarch64-darwin pyrite
            expect fast-pyrite-push log <<EOF
            nix eval --impure --raw --expr builtins.currentSystem
            nix-fast-build --niks3-server https://niks3.scientistexperience.net --remote pyrite.vanixiets.internal --eval-workers 2 --eval-max-memory-size 2048 --no-download --retries 2 ${tail} .#checks.aarch64-darwin
            EOF

            run fast-bad-remote 1 fast auto off "" magnetit
            expect fast-bad-remote log </dev/null
            expect fast-bad-remote err <<EOF
            remote must be magnetite|pyrite (got 'magnetit')
            EOF

            run fast-bad-nom 1 fast maybe off "" magnetite
            expect fast-bad-nom log </dev/null
            expect fast-bad-nom err <<EOF
            nom must be auto|on|off
            EOF

            run ifd 1 ifd "x86_64-linux aarch64-linux aarch64-darwin" 4 4096
            expect ifd out <<EOF
            checks.x86_64-linux: 3 attributes evaluated with import-from-derivation disallowed
            EOF
            expect ifd err <<EOF
            check-ifd: evaluating with stock (${nej})
            checks.aarch64-linux.package-ifd:        error: import from derivation is not supported: /nix/store/4a1b2c3d4e5f6g7h8i9j0k1l2m3n4o5p-ifd-source.drv is not built
            checks.aarch64-darwin: nix-eval-jobs exited 2
            EOF
            expect ifd log <<EOF
            nix-eval-jobs --flake .#checks.x86_64-linux --force-recurse --workers 4 --max-memory-size 4096 --option allow-import-from-derivation false --option eval-cache false --option accept-flake-config true
            nix-eval-jobs --flake .#checks.aarch64-linux --force-recurse --workers 4 --max-memory-size 4096 --option allow-import-from-derivation false --option eval-cache false --option accept-flake-config true
            nix-eval-jobs --flake .#checks.aarch64-darwin --force-recurse --workers 4 --max-memory-size 4096 --option allow-import-from-derivation false --option eval-cache false --option accept-flake-config true
            EOF

            PATH=${ietsMarker}/bin:$PATH run ifd-clean 0 ifd x86_64-linux 2 2048
            expect ifd-clean out <<EOF
            checks.x86_64-linux: 3 attributes evaluated with import-from-derivation disallowed
            EOF
            expect ifd-clean err <<EOF
            check-ifd: evaluating with iets (${nej})
            EOF
            expect ifd-clean log <<EOF
            nix-eval-jobs --flake .#checks.x86_64-linux --force-recurse --workers 2 --max-memory-size 2048 --option allow-import-from-derivation false --option eval-cache false --option accept-flake-config true
            EOF

            STUB_DRY_RUN=${fixtures}/dry-run-built.txt run uncached-built 0 uncached darwinConfigurations.stibnite.system
            expect uncached-built out <<EOF
            these 2 derivations will be built:
            hello-2.12
            darwin-system-26.05

            these 1 paths will be fetched (0.05 MiB download, 0.20 MiB unpacked):
            libiconv-109
            EOF
            expect uncached-built log <<EOF
            nix build .#darwinConfigurations.stibnite.system --dry-run
            EOF

            STUB_DRY_RUN=${fixtures}/dry-run-cached.txt run uncached-cached 0 uncached darwinConfigurations.stibnite.system
            expect uncached-cached out <<EOF
            all derivations cached

            these 2 paths will be fetched (1.00 MiB download, 4.00 MiB unpacked):
            bash-5.3
            coreutils-9.8
            EOF

            STUB_CLASS=nixos STUB_DRY_RUN=${fixtures}/dry-run-cached.txt run machine-nixos 0 uncached-machine magnetite
            if ! grep -qx 'nix build .#nixosConfigurations.magnetite.config.system.build.toplevel --dry-run' "$TMPDIR/machine-nixos/log"; then
              echo "FAIL machine-nixos: no dry run of the NixOS toplevel"
              cat "$TMPDIR/machine-nixos/log"
              failed=1
            fi

            STUB_CLASS=darwin STUB_DRY_RUN=${fixtures}/dry-run-cached.txt run machine-darwin 0 uncached-machine stibnite
            if ! grep -qx 'nix build .#darwinConfigurations.stibnite.system --dry-run' "$TMPDIR/machine-darwin/log"; then
              echo "FAIL machine-darwin: no dry run of the darwin system"
              cat "$TMPDIR/machine-darwin/log"
              failed=1
            fi

            STUB_CLASS= run machine-unknown 1 uncached-machine nosuch
            expect machine-unknown err <<EOF
            unknown hostname: nosuch is not in flake.lib.hosts
            darwin: stibnite
            nixos: magnetite
            EOF

            STUB_CLASS=home run machine-home 1 uncached-machine crs58
            expect machine-home err <<EOF
            crs58 is a home host and has no system configuration
            darwin: stibnite
            nixos: magnetite
            EOF
            if grep -q ' build ' "$TMPDIR/machine-unknown/log" "$TMPDIR/machine-home/log"; then
              echo "FAIL machine-unknown/machine-home: a dry run ran"
              failed=1
            fi

            # identity runs in a repository of two commits; rev resolves to a full
            # commit id, from which both apps are taken.
            top=$PWD repo=$TMPDIR/repo
            git init -q "$repo"
            mkdir -p "$repo/modules/lib"
            touch "$repo/modules/lib/_fleet-source.nix"
            git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m first
            first=$(git -C "$repo" rev-parse HEAD)
            git -C "$repo" -c user.name=t -c user.email=t@t commit -q --allow-empty -m second
            head=$(git -C "$repo" rev-parse HEAD)
            cd "$repo"

            run identity 0 identity "x86_64-linux aarch64-darwin" "" 2 commit
            expect identity log <<EOF
            nix run --accept-flake-config $repo?rev=$head#nix-eval-jobs-identity -- --rev $head --evaluators commit --workers 2 x86_64-linux aarch64-darwin
            nix run --accept-flake-config $repo?rev=$head#nix-classic-identity -- --rev $head
            EOF

            STUB_IDENTITY_STATUS=1 run identity-rev-fails 1 identity aarch64-darwin "''${first:0:8}" 3 path
            expect identity-rev-fails log <<EOF
            nix run --accept-flake-config $repo?rev=$first#nix-eval-jobs-identity -- --rev $first --evaluators path --workers 3 aarch64-darwin
            nix run --accept-flake-config $repo?rev=$first#nix-classic-identity -- --rev $first
            EOF

            run identity-missing 1 identity aarch64-darwin 0123abcd 2 commit
            expect identity-missing log </dev/null
            expect identity-missing err <<EOF
            identity: 0123abcd is not a commit in $repo; fetch it first (git fetch origin <branch>)
            EOF

            mkdir "$repo/.jj"
            run identity-jj-no-rev 1 identity aarch64-darwin "" 2 commit
            expect identity-jj-no-rev log </dev/null
            expect identity-jj-no-rev err <<EOF
            identity: pass the commit to check (for example a change's commit id or origin/main)
            EOF

            run identity-jj-rev 0 identity aarch64-darwin "$first" 2 commit
            expect identity-jj-rev log <<EOF
            nix run --accept-flake-config $repo?rev=$first#nix-eval-jobs-identity -- --rev $first --evaluators commit --workers 2 aarch64-darwin
            nix run --accept-flake-config $repo?rev=$first#nix-classic-identity -- --rev $first
            EOF

            cd "$top"

            run flake 0 flake
            expect flake out <<EOF
            Running nix flake check...
            EOF
            expect flake log <<EOF
            nix --accept-flake-config flake check -L --show-trace
            EOF

            run unknown 2 nosuch

            [ "$failed" = 0 ] || exit 1
            touch "$out"
          '';
    };
}
