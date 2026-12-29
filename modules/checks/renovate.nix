# Schema validation for modules/lib/renovate-rules.json, and .github/renovate.json
# switches Renovate off.
#
# The rules stand apart from the place where Renovate looks for them, because
# this repository's dependencies are updated in sciexp/orbifold, and any
# Renovate that reads this repository must leave it alone.
#
# Renovate config errors are otherwise only discovered by the hosted bot, which
# reports them as a "Config Warning" issue on the repository after a push has
# already landed. `renovate-config-validator` ships in the same nixpkgs
# `renovate` derivation as the bot itself, so the schema this validates is the
# schema the running version enforces.
#
# Scope, stated plainly so no one over-trusts a green check: this is a SCHEMA
# check. It catches unknown option names, wrong types, malformed regex, and
# configs needing migration (`--strict`). It cannot see whether a rule means
# what its author intended. A `matchPackageNames` naming the wrong owner, a
# customManager regex capturing a branch name where a version belongs, or a
# package group that is simply missing are all valid config and all pass here.
# None of this repository's actual renovate defects would have been caught by
# this check.
#
# Hermetic: the validator resolves nothing over the network. `validateConfig`
# checks the config tree against the option definitions compiled into the
# binary; `extends` preset resolution is a separate step that only a real
# renovate run performs. Verified by building this check in the nix sandbox,
# which has no network.
#
# The config is copied to `.github/renovate.json` in the build directory and
# the validator is invoked with no file arguments so it auto-detects it. That
# path matters: `getConfigFileNames()` lists `.github/renovate.json` as a
# default location and auto-detected files are validated as `repo` config,
# whereas a file passed as an argument is treated as *global* self-hosted
# config unless `--no-global` is also given (lib/config-validator.ts). Our file
# is repo config, so auto-detection is the honest invocation.
#
# Evaluation also holds the rule that sets minimumReleaseAge to exactly the
# pinned packages (pkgs/by-name/*/pin.json) the default dev shell lists.
#
# And it holds the flake inputs that the nix manager leaves alone: each is an
# input, and each input pinned to a version is among them, since the manager
# would ask again and again for a commit that `nix flake update` never takes.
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
      byName = ../../pkgs/by-name;
      shell = map (drv: drv.outPath or null) self'.devShells.default.nativeBuildInputs;
      shellPins = lib.filter (
        name:
        builtins.pathExists (byName + "/${name}/pin.json")
        && lib.elem (self'.packages.${name}.outPath or "") shell
      ) (lib.attrNames (builtins.readDir byName));
      aged = lib.concatMap (rule: rule.matchDepNames) (
        lib.filter (rule: rule ? minimumReleaseAge) (lib.importJSON ../lib/renovate-rules.json).packageRules
      );
      public = lib.importJSON ../../.github/renovate.json;

      lock = lib.importJSON ../../flake.lock;
      inputs = lock.nodes.${lock.root}.inputs;
      pinned = lib.filter (
        name:
        builtins.isString inputs.${name}
        &&
          builtins.match "(v|argo-cd-)?[0-9]+[.][0-9]+.*" (lock.nodes.${inputs.${name}}.original.ref or "")
          != null
      ) (lib.attrNames inputs);
      leftAlone = lib.concatMap (rule: rule.matchDepNames) (
        lib.filter (
          rule: rule.matchManagers or [ ] == [ "nix" ] && !(rule.enabled or true)
        ) (lib.importJSON ../lib/renovate-rules.json).packageRules
      );
      unheld = names: {
        missing = lib.subtractLists names pinned;
        unknown = lib.subtractLists (lib.attrNames inputs) names;
      };
    in
    {
      testSizes.checks =
        {
          x86_64-linux = {
            renovate-config.class = "small";
          };
          aarch64-darwin = {
            renovate-config.class = "small";
          };
        }
        .${system} or { };
      checks.renovate-config =
        assert lib.assertMsg (lib.sort lib.lessThan aged == shellPins)
          "renovate-config: modules/lib/renovate-rules.json ages ${toString aged}, but the dev shell's pinned packages are ${toString shellPins}";
        assert lib.assertMsg
          (
            unheld leftAlone == {
              missing = [ ];
              unknown = [ ];
            }
          )
          "renovate-config: modules/lib/renovate-rules.json has the nix manager raise inputs pinned to a version, or names what is no input: ${builtins.toJSON (unheld leftAlone)}";
        assert lib.assertMsg (
          unheld (lib.remove "cilium-src" leftAlone ++ [ "planted" ]) == {
            missing = [ "cilium-src" ];
            unknown = [ "planted" ];
          }
        ) "renovate-config: a pinned input left out of the list, or a name that is no input, is not seen";
        assert lib.assertMsg
          (
            removeAttrs public [
              "$schema"
              "description"
            ] == {
              enabled = false;
            }
          )
          "renovate-config: .github/renovate.json must hold enabled = false, a description and the schema, and nothing else";
        pkgs.runCommand "renovate-config"
          {
            nativeBuildInputs = [ pkgs.renovate ];
            passthru.meta.description = "Validate modules/lib/renovate-rules.json against the renovate config schema";
          }
          ''
            mkdir -p .github
            cp ${../lib/renovate-rules.json} .github/renovate.json

            # The validator writes nothing, but node tooling resolves $HOME.
            export HOME="$PWD/home"
            mkdir -p "$HOME"

            echo "Validating modules/lib/renovate-rules.json with renovate ${pkgs.renovate.version}..."
            renovate-config-validator --strict

            echo "OK: renovate config is schema-valid (semantics are not checked)"
            touch $out
          '';
    };
}
