# Schema validation for .github/renovate.json.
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
# Evaluation also holds that no pinned package (pkgs/by-name/*/pin.json) whose
# release has a date merges by itself before that is three days old: those in the
# default dev shell run from a checkout of main as soon as it is entered, before
# any activation.
#
# And it holds the flake inputs that the nix manager leaves alone: each is an
# input, and each input pinned to a version is among them, since the manager
# would ask again and again for a commit that `nix flake update` never takes.
{ lib, ... }:
{
  perSystem =
    {
      pkgs,
      system,
      ...
    }:
    let
      byName = ../../pkgs/by-name;
      rules = (lib.importJSON ../../.github/renovate.json).packageRules;
      pins = lib.filter (name: builtins.pathExists (byName + "/${name}/pin.json")) (
        lib.attrNames (builtins.readDir byName)
      );
      # Names with a "!" say what a rule is not for.
      admits =
        one: names:
        if lib.any (lib.hasPrefix "!") names then !lib.elem "!${one}" names else lib.elem one names;
      # What the rules for pins add up to for one of them, as Renovate joins them:
      # the later wins.
      ruledFor =
        rules: name:
        let
          inherit (lib.importJSON (byName + "/${name}/pin.json")) source;
          datasource = if source ? gitCommit then "git-refs" else "custom.${name}";
        in
        lib.foldl' (sum: rule: sum // rule) { automerge = true; } (
          lib.filter (
            rule:
            rule.matchManagers or [ ] == [ "custom.jsonata" ]
            && lib.elem name (rule.matchDepNames or [ name ])
            && admits datasource (rule.matchDatasources or [ datasource ])
            && !(rule ? matchUpdateTypes)
          ) rules
        );
      # A commit has no date that Renovate reads, nor has a supplier's own file,
      # but for Tern's.
      dated =
        name:
        let
          inherit (lib.importJSON (byName + "/${name}/pin.json")) source;
        in
        !(source ? gitCommit || source ? vendorText || source ? vendorJson) || name == "stencil-tern";
      unaged =
        rules:
        lib.filter (
          name:
          let
            ruled = ruledFor rules name;
          in
          ruled.automerge
          && (
            ruled.minimumReleaseAge or null != "3 days"
            || (ruled.minimumReleaseAgeBehaviour or "timestamp-required" != "timestamp-required" && dated name)
          )
        ) pins;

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
        lib.filter (rule: rule.matchManagers or [ ] == [ "nix" ] && !(rule.enabled or true)) rules
      );
      # What a rule for the inputs names, so that no misspelt one merges by itself.
      misnamed =
        rules:
        lib.subtractLists (lib.attrNames inputs) (
          lib.concatMap (rule: rule.matchDepNames or [ ]) (
            lib.filter (rule: rule.matchManagers or [ ] == [ "nix" ]) rules
          )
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
        assert lib.assertMsg (unaged rules == [ ])
          "renovate-config: .github/renovate.json lets these merge by themselves before they are three days old: ${toString (unaged rules)}";
        assert lib.assertMsg (
          unaged (
            rules
            ++ [
              {
                matchManagers = [ "custom.jsonata" ];
                matchDepNames = [ "likec4" ];
                minimumReleaseAge = null;
              }
            ]
          ) == [ "likec4" ]
        ) "renovate-config: a pinned package that loses its three days is not seen";
        assert lib.assertMsg
          (
            unaged (
              rules
              ++ [
                {
                  matchManagers = [ "custom.jsonata" ];
                  matchDepNames = [
                    "likec4"
                    "stencil-tern"
                    "claude-code"
                  ];
                  minimumReleaseAgeBehaviour = "timestamp-optional";
                }
              ]
            ) == [
              "likec4"
              "stencil-tern"
            ]
          )
          "renovate-config: a pinned package whose date is not waited for is not seen, or one without a date is";
        assert lib.assertMsg
          (
            unheld leftAlone == {
              missing = [ ];
              unknown = [ ];
            }
          )
          "renovate-config: .github/renovate.json has the nix manager raise inputs pinned to a version, or names what is no input: ${builtins.toJSON (unheld leftAlone)}";
        assert lib.assertMsg (
          unheld (lib.remove "cilium-src" leftAlone ++ [ "planted" ]) == {
            missing = [ "cilium-src" ];
            unknown = [ "planted" ];
          }
        ) "renovate-config: a pinned input left out of the list, or a name that is no input, is not seen";
        assert lib.assertMsg (
          misnamed rules == [ ]
          &&
            misnamed [
              {
                matchManagers = [ "nix" ];
                matchDepNames = [ "planted" ];
              }
            ] == [ "planted" ]
        ) "renovate-config: a rule for flake inputs names what is no input: ${toString (misnamed rules)}";
        pkgs.runCommand "renovate-config"
          {
            nativeBuildInputs = [ pkgs.renovate ];
            passthru.meta.description = "Validate .github/renovate.json against the renovate config schema";
          }
          ''
            mkdir -p .github
            cp ${../../.github/renovate.json} .github/renovate.json

            # The validator writes nothing, but node tooling resolves $HOME.
            export HOME="$PWD/home"
            mkdir -p "$HOME"

            echo "Validating .github/renovate.json with renovate ${pkgs.renovate.version}..."
            renovate-config-validator --strict

            echo "OK: renovate config is schema-valid (semantics are not checked)"
            touch $out
          '';
    };
}
