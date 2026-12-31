# Renovate reads every version, commit and digest written by hand, so that its
# dashboard shows a newer one, or `untracked` names the file with a reason.
# Evaluation holds the versions that follow another value here equal to it.
{
  config,
  inputs,
  lib,
  ...
}:
let
  ownProgram = "the version of a program of this repository";
  sample = "a sample in a test";
  k3sImage = "an image that k3s names, so it moves with k3s";
  untracked = {
    "modules/kubernetes/{cert-manager,cilium,gateway,step-ca}/images.json" =
      "the images its chart names, and the chart is a flake input";
    "modules/kubernetes/{local-path,servicelb}/images.json" = k3sImage;
    "modules/kubernetes/images.json" =
      "k3s, Flux (flux.nix), its operator (flux-web-ui's pin) and nixkube name these images";
    "modules/lib/hosts.nix" = "a host's stateVersion, which stays";
    "modules/lib/secret-rotation/activation-floor.nix" = "a commit of this repository";
    "modules/machines/darwin/stibnite/commit-title-record.nix" =
      "a commit of sciexp/orbifold, updated by hand when the program it builds changes";
    "modules/nixos/omnigraph-server.nix" = "the release that created the stored data, which stays";
    "modules/nixpkgs/overlays/gh-stack.nix" =
      "the commit of nixpkgs' release, which structure-release-alignment-gh-stack-tag holds";
    "modules/terranix/gcp.nix" = "the major version of a provider that nixpkgs supplies";
    "modules/vm-tests/devloop-ingest.nix" = sample;
    "modules/vm-tests/greptimedb-rollback.nix" =
      "the previous GreptimeDB version, which the test upgrades from and rolls back to";
    "pkgs/by-name/apm-skills-compose/deps.nix" = sample;
    "pkgs/by-name/buzz-git-sign-nostr/package.nix" = "git's empty tree";
    "pkgs/by-name/{ghq-shared,realize-pin,vanixiets-docs,vanixiets-docs-deps,vanixiets-publish,would-build}/package.nix" =
      ownProgram;
    "pkgs/by-name/omnigent/{package,frizbee}.nix" = "what the tracked release of omnigent asks for";
    "pkgs/by-name/omp-fastembed-runtime/package.nix" =
      "the model omp's own fastembed fetches, for a test";
    "pkgs/by-name/prose-gate/package.nix" = ownProgram;
    "pkgs/by-name/tart-guest-agent/package.nix" =
      "the version's name; its commit is tracked in modules/vm-tests/darwin/base.nix";
  };
  versionFiles = lib.fileset.fileFilter (
    file:
    file.hasExt "nix" && !lib.hasSuffix ".test.nix" file.name
    || lib.elem file.name [
      "apm.yml"
      "images.json"
      "srcs.json"
    ]
  );
  scanned = lib.fileset.toSource {
    root = ../..;
    fileset =
      lib.fileset.difference
        (lib.fileset.unions [
          ../../.github/renovate.json
          ../../flake.nix
          (versionFiles ../../modules)
          (versionFiles ../../pkgs)
          (versionFiles ../../kubernetes)
        ])
        (
          lib.fileset.unions [
            ../../modules/checks
            ../../pkgs/by-name/realize-pin/tests
            ../../pkgs/disabled
          ]
        );
  };
  themes = lib.importJSON "${inputs.catppuccin}/pkgs/sources.json";
  strayThemes = lib.filter (name: inputs."catppuccin-${name}".rev != themes.${name}.rev) [
    "bottom"
    "starship"
  ];
  actionsNix = lib.head (
    builtins.match ".*nix-version:.*default: \"([0-9.]+)\".*hatchet:.*" (
      builtins.readFile ../../.github/actions/setup-nix/action.yml
    )
  );
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      fleetNix = lib.head (lib.splitString "+" (config.flake.lib.fleetNix pkgs).version);
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        versions-tracked.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        versions-tracked =
          assert lib.assertMsg (actionsNix == fleetNix)
            "versions-tracked: .github/actions/setup-nix installs Nix ${actionsNix}, but the fleet runs ${fleetNix}";
          assert lib.assertMsg (strayThemes == [ ])
            "versions-tracked: catppuccin/nix names another commit for ${toString strayThemes}, inputs of flake.nix";
          pkgs.runCommand "versions-tracked"
            {
              nativeBuildInputs = [
                pkgs.jq
                pkgs.nodejs
              ];
              untracked = builtins.toJSON untracked;
              passAsFile = [ "untracked" ];
              passthru.meta.description = "Every version written by hand is read by Renovate or named with a reason";
            }
            ''
              scan() { node ${./versions-tracked/scan.mjs} "$@"; }
              scan ${scanned} "$untrackedPath"

              cp -r ${scanned} mutant
              chmod -R u+w mutant
              echo '{ version = "9.8.7"; }' > mutant/modules/unread.nix
              if scan mutant "$untrackedPath" 2> unread.err; then
                echo "FAIL: a version nobody reads passed" >&2
                exit 1
              fi
              diff - unread.err <<< "modules/unread.nix: 9.8.7 is read by no Renovate manager"

              jq '. + { "flake.nix": "none" }' "$untrackedPath" > unused.json
              if scan ${scanned} unused.json 2> unused.err; then
                echo "FAIL: an entry nothing needs passed" >&2
                exit 1
              fi
              diff - unused.err <<< "flake.nix is excused, and has no such version"
              touch "$out"
            '';
      };
    };
}
