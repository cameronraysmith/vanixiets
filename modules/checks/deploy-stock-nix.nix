# checks.x86_64-linux.deploy-stock-nix: what a host, a cluster or a gate
# consumes is evaluated by the fleet's stock Nix even where `nix` is iets'
# classic mode (modules/lib/nix-classic.nix). Two lists, one place:
# - `programs`: each entry point and the program in it that runs `nix` from
#   PATH (nh before activation, nixidy rendering manifests). The check builds
#   the PATH the entry point gives the program (an app's exported prefix, the
#   devShell's inputs in order) with the classic wrapper after it, resolves the
#   program, then `nix` as that program sees it, and fails on the wrapper.
# - `recipes`: justfile recipes whose own nix calls produce such a result;
#   each must call `{{nix_stock}}` and no `{{nix_cmd}}` or bare `nix`.
# Also nix-direnv (flake.lib.nixDirenv, every home's): its preflight, sourced
# with the classic wrapper first on PATH, must pick another `nix`; every
# nix-direnv call would fall back from the wrapper with a notice. And .envrc's
# `nix_direnv_version` guard must accept that build: a version above it fails
# the guard, and upstream's direnvrc, downloaded in its place, restores the
# PATH lookup; a missing guard fails too. Compared in the build, with sort -V,
# so a failure is this check's message rather than an evaluation error.
# Mutants, seen failing:
# - pkgs.nh in place of flake.lib.withFleetNix in modules/darwin/app.nix;
# - pkgs.nix dropped from the k3d-full app;
# - nixDirenv without its patch;
# - .envrc requiring a newer nix-direnv;
# - .envrc without its version guard.
#
# One system: the apps and the devShell are the same expression on every system.
{ config, ... }:
let
  flakeLib = config.flake.lib;
in
{
  perSystem =
    {
      config,
      lib,
      pkgs,
      system,
      ...
    }:
    let
      classic = flakeLib.nixClassic pkgs;
      nixDirenv = flakeLib.nixDirenv pkgs;
      app = name: program: {
        inherit program;
        path = "$(prefix ${config.apps.${name}.program})";
      };
      programs = {
        darwin = app "darwin" "nh";
        os = app "os" "nh";
        home = app "home" "nh";
        devShell = {
          program = "nh";
          path = lib.makeBinPath config.devShells.default.nativeBuildInputs;
        };
        nixidy-build = app "nixidy-build" "nixidy";
        nixidy-bootstrap = app "nixidy-bootstrap" "nixidy";
        # nixidy-sync runs its own nixidy-build over packages.nixidy, the next entry.
        nixidy = {
          program = "nixidy";
          path = "${config.packages.nixidy}/bin";
        };
        # k3d-full builds the cluster config ctlptl reads; behind `just k3d up` and `just k3d down`.
        k3d-full = app "k3d-full" "nix";
      };
      recipes = [
        "agents::skills-index"
      ];
      justfiles = lib.fileset.toSource {
        root = ../..;
        fileset = lib.fileset.unions [
          ../../justfile
          ../../justfiles
        ];
      };
      recipeBody = pkgs.writeText "recipe-body.jq" ''
        ($recipe | split("::")) as $path
        | (reduce $path[:-1][] as $module (.; .modules[$module]) | .recipes[$path[-1]].body // [])
        | map(map(if type == "string" then . elif .[0][0] == "variable" then "{{" + .[0][1] + "}}" else "{{}}" end) | join(""))
        | join("\n")
      '';
      envrc = builtins.path {
        path = ../../.envrc;
        name = "envrc";
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        deploy-stock-nix.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        deploy-stock-nix =
          pkgs.runCommand "deploy-stock-nix"
            {
              nativeBuildInputs = [
                pkgs.just
                pkgs.jq
              ];
            }
            ''
              prefix() { sed -n 's/^export PATH="\(.*\):\$PATH"$/\1/p' "$1"; }
              classic=${classic}/bin/nix
              failed=0
              ${lib.concatStrings (
                lib.mapAttrsToList (name: e: ''
                  path="${e.path}:${classic}/bin"
                  p=$(PATH=$path command -v ${e.program}) || p=/dev/null
                  nix=$(PATH="$(prefix "$p"):$path" command -v nix)
                  if [ "$nix" = "$classic" ]; then
                    echo "${name}: ${e.program} ($p) runs the classic wrapper"
                    failed=1
                  else
                    echo "${name}: ${e.program} ($p) runs $nix"
                  fi
                '') programs
              )}
              HOME=$TMPDIR just --justfile ${justfiles}/justfile --dump --dump-format json > dump.json
              for r in ${lib.escapeShellArgs recipes}; do
                body=$(jq -r --arg recipe "$r" -f ${recipeBody} dump.json)
                if [ -z "$body" ] || ! grep -q '{{nix_stock}}' <<<"$body" \
                  || grep -qE '\{\{nix_cmd\}\}|(^|[^_{[:alnum:]-])nix (build|eval|run|develop|shell|hash|path-info)' <<<"$body"; then
                  echo "just $r: does not evaluate with {{nix_stock}} alone"
                  failed=1
                else
                  echo "just $r: {{nix_stock}}"
                fi
              done
              nix=$(PATH="${classic}/bin:$PATH" bash -c '
                log_error() { echo "$*" >&2; }
                log_status() { :; }
                has() { command -v "$1" >/dev/null; }
                watch_file() { :; }
                PATH_add() { :; }
                direnv_layout_dir() { echo "$TMPDIR/direnv-layout"; }
                direnv=true NIX_DIRENV_SKIP_VERSION_CHECK=1
                source "$1"
                _nix_direnv_preflight >&2 && echo "$_nix_direnv_nix"
              ' nix-direnv ${nixDirenv}/share/nix-direnv/direnvrc)
              if [ -z "$nix" ] || [ "$nix" = "$classic" ]; then
                echo "nix-direnv: runs ''${nix:-no nix}"
                failed=1
              else
                echo "nix-direnv: runs $nix"
              fi
              packaged=${nixDirenv.version}
              required=$(sed -n '/nix_direnv_version "/{s/.*nix_direnv_version "\([^"]*\)".*/\1/p;q}' ${envrc})
              if [ -z "$required" ]; then
                echo ".envrc: no nix_direnv_version guard; packaged nix-direnv is $packaged"
                failed=1
              elif [ "$(printf '%s\n' "$packaged" "$required" | sort -V | tail -n 1)" != "$packaged" ]; then
                echo ".envrc: requires nix-direnv $required, packaged is $packaged"
                failed=1
              else
                echo ".envrc: requires nix-direnv $required, packaged is $packaged"
              fi
              if [ "$failed" -ne 0 ]; then exit 1; fi
              touch $out
            '';
      };
    };
}
