{
  description = "vanixiets: infrastructure from nix with flake-parts and clan";

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);

  inputs = {
    # An input uses our nixpkgs with `follows`, except where we want its packages
    # ready-built from its own cache; say at the input which cache it is.
    # sops-nix, niks3, nix-tarmac, nix-grpc-store, tincr and harmonia follow
    # although modules/lib/caches.nix names a cache for them: it has their
    # packages only while both use the same nixpkgs revision.

    nixpkgs.url = "https://channels.nixos.org/nixos-unstable-small/nixexprs.tar.xz";
    systems.url = "github:nix-systems/default";

    # ~keep Restore with `stable` in modules/nixpkgs/overlays/channels.nix, after checking that channels.nixos.org publishes the darwin channel.
    # nixpkgs-darwin-stable.url = "https://channels.nixos.org/nixpkgs-26.11-darwin/nixexprs.tar.xz";
    # nixpkgs-linux-stable.url = "https://channels.nixos.org/nixos-26.11/nixexprs.tar.xz";

    # Only the guest of stibnite's Linux builder, a nixpkgs-unstable release
    # pinned and moved by hand (modules/clan/services/nix-builders/README.md):
    # no machine here could build a guest cache.nixos.org lacks.
    # Held back: moved by hand, so that the guest comes from cache.nixos.org.
    # Open: nothing. Next: take a release the cache has at a nixpkgs update.
    nixpkgs-linux-builder.url = "https://releases.nixos.org/nixpkgs/nixpkgs-27.05pre1144026.1e69be93f906/nixexprs.tar.xz";
    nixpkgs-linux-builder.flake = false;

    flake-parts.url = "github:hercules-ci/flake-parts";
    flake-parts.inputs.nixpkgs-lib.follows = "nixpkgs";

    nix-index-database.url = "github:nix-community/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";

    nix-darwin.url = "github:nix-darwin/nix-darwin";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";

    home-manager.url = "github:nix-community/home-manager";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";

    # Typed configuration only; pyrite runs and validates with nixpkgs' niri.
    niri-flake.url = "github:epireyn/niri-flake";
    niri-flake.inputs.nixpkgs.follows = "nixpkgs";
    niri-flake.inputs.nixpkgs-stable.follows = "nixpkgs";

    # Pinned to the release tag equal to nixpkgs' dux-shell version, so the
    # imported home-manager module is the release the running shell was built
    # from. pyrite-desktop.nix holds it to the packaged version, so the tag is
    # raised together with nixpkgs; Renovate only shows a newer one.
    dms-src.url = "github:duxlabs-dev/dux-shell/v2.2.0";
    dms-src.flake = false;

    # The flake repackages upstream release binaries and publishes no binary
    # cache, so following our nixpkgs and home-manager forfeits no
    # substitution; home-manager.follows makes its Firefox module code ours.
    zen-browser.url = "github:0xc000022070/zen-browser-flake";
    zen-browser.inputs.nixpkgs.follows = "nixpkgs";
    zen-browser.inputs.home-manager.follows = "home-manager";

    sops-nix.url = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";

    import-tree.url = "github:vic/import-tree";

    pkgs-by-name-for-flake-parts.url = "github:drupol/pkgs-by-name-for-flake-parts";

    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

    git-hooks.url = "github:cachix/git-hooks.nix";
    git-hooks.inputs.nixpkgs.follows = "nixpkgs";
    git-hooks.inputs.flake-compat.follows = "";

    lazyvim-nix.url = "github:pfassina/lazyvim-nix/v16.1.0";
    lazyvim-nix.inputs.nixpkgs.follows = "nixpkgs";

    nix2container.url = "github:nlewo/nix2container";
    nix2container.inputs.nixpkgs.follows = "nixpkgs";

    niks3.url = "github:Mic92/niks3";
    niks3.inputs.nixpkgs.follows = "nixpkgs";

    nix-tarmac.url = "github:Mic92/nix-tarmac";
    nix-tarmac.inputs.nixpkgs.follows = "nixpkgs";

    nix-grpc-store.url = "github:Mic92/nix-grpc-store";
    nix-grpc-store.inputs.nixpkgs.follows = "nixpkgs";
    nix-grpc-store.inputs.niks3.follows = "niks3";

    tincr.url = "github:Mic92/tincr";
    tincr.inputs.nixpkgs.follows = "nixpkgs";
    tincr.inputs.fenix.follows = "";

    harmonia.url = "github:nix-community/harmonia";
    harmonia.inputs.nixpkgs.follows = "nixpkgs";

    nixbot.url = "github:Mic92/nixbot";
    nixbot.inputs.nixpkgs.follows = "nixpkgs";

    # nixbot's production evaluator, changed by a bump at magnetite's next
    # deploy; a bump is merged only after `just eval-identity` passes on it.
    # A released tag: its main branch carries what no release has yet.
    # No follows: its build is substituted from cache.numtide.com.
    iets.url = "github:numtide/iets/v0.5.1";

    gitea-mq.url = "github:Mic92/gitea-mq";
    gitea-mq.inputs.nixpkgs.follows = "nixpkgs";

    # The host agent of fleet convergence (modules/system/fleet-convergence.nix),
    # pinned to a reviewed commit, since it evaluates and activates each
    # converging host. Only its module and package expressions are used: the
    # package is built with our nixpkgs (pkgs/by-name/comin), so its own
    # nixpkgs stays unredirected and unused; the inputs nothing here uses
    # follow ours or are dropped.
    # renovate: datasource=github-tags depName=nlewo/comin currentValue=v0.15.0
    comin.url = "github:nlewo/comin/fdc631cb98a9416440f9571205e1a3ce70178c4b";
    comin.inputs.treefmt-nix.follows = "treefmt-nix";
    comin.inputs.flake-compat.follows = "";

    # The version of ironstar that people use, named by its commit so that no
    # update of the lock raises it: modules/machines/nixos/magnetite/ironstar-main.nix.
    # It keeps its own nixpkgs, because production runs the very build that the
    # stage has run.
    # renovate: datasource=git-refs depName=sciexp/ironstar packageName=https://github.com/sciexp/ironstar currentValue=main
    ironstar.url = "github:sciexp/ironstar/64ee84f4c3e64f2768aea0e8786138870178d51b";

    hercules-ci-effects.url = "github:hercules-ci/hercules-ci-effects";
    hercules-ci-effects.inputs.flake-parts.follows = "flake-parts";
    hercules-ci-effects.inputs.nixpkgs.follows = "nixpkgs";

    clan-core.url = "https://git.clan.lol/clan/clan-core/archive/main.tar.gz";
    clan-core.inputs.sops-nix.follows = "sops-nix";
    clan-core.inputs.disko.follows = "disko";
    clan-core.inputs.flake-parts.follows = "flake-parts";
    clan-core.inputs.treefmt-nix.follows = "treefmt-nix";
    clan-core.inputs.nix-darwin.follows = "nix-darwin";
    clan-core.inputs.systems.follows = "systems";

    terranix.url = "github:terranix/terranix";
    terranix.inputs.flake-parts.follows = "flake-parts";
    terranix.inputs.nixpkgs.follows = "nixpkgs";
    terranix.inputs.systems.follows = "systems";

    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    nixos-hardware.url = "github:NixOS/nixos-hardware";
    nixos-hardware.inputs.nixpkgs.follows = "nixpkgs";

    srvos.url = "github:nix-community/srvos";
    srvos.inputs.nixpkgs.follows = "nixpkgs";

    direnv-instant.url = "github:Mic92/direnv-instant";
    direnv-instant.inputs.nixpkgs.follows = "nixpkgs";
    direnv-instant.inputs.flake-parts.follows = "flake-parts";

    bun2nix.url = "github:nix-community/bun2nix";
    bun2nix.inputs.nixpkgs.follows = "nixpkgs";
    bun2nix.inputs.flake-parts.follows = "flake-parts";
    bun2nix.inputs.systems.follows = "systems";
    bun2nix.inputs.treefmt-nix.follows = "treefmt-nix";

    # Fork of pietdevries94/playwright-web-flake adding side-by-side darwin WebKit builds.
    # Tags mirror upstream's names, so `1.65.1` is our tree, not upstream's, and
    # dropping the fork stays a one-word owner swap. Never bulk-push tags from a
    # fork clone: it creates upstream tags for versions we have not yet rebased
    # onto, which renovate's github-tags datasource then offers as newest.
    # Held back: likec4 asks for exactly this version, and nixpkgs is newer.
    # Open: when a likec4 release asks for a newer one.
    # Next: at every likec4 update, tag that version in the fork and move this.
    playwright-web-flake.url = "github:cameronraysmith/playwright-web-flake/1.65.1";
    playwright-web-flake.inputs.nixpkgs.follows = "nixpkgs";

    # The agent CLI pins an alpha Playwright core; keep its browsers independent
    # of the stable docs-test runtime above.
    playwright-cli.url = "github:halfwhey/nix-playwright-nightly";
    playwright-cli.inputs.nixpkgs.follows = "nixpkgs";

    # Held back: a fork's branch of November 2024, and upstream has stood still
    # since. Only pkgs/by-name/atuin-format uses it.
    # Open: nothing. Next: write that wrapper with nixpkgs, then drop the input
    # and its overlay.
    nuenv.url = "github:hallettj/nuenv/writeShellApplication";
    nuenv.inputs.nixpkgs.follows = "nixpkgs";
    nuenv.inputs.rust-overlay.follows = "rust-overlay";

    llm-agents.url = "github:numtide/llm-agents.nix";

    # Delta repackages Zed Industries' release binaries and publishes no binary
    # cache, so following nixpkgs forfeits nothing; its README requires it so
    # the bundled glibc matches the host's Mesa.
    delta.url = "github:zed-industries/delta-nix";
    delta.inputs.nixpkgs.follows = "nixpkgs";

    rust-overlay.url = "github:oxalica/rust-overlay";
    rust-overlay.inputs.nixpkgs.follows = "nixpkgs";

    hermes-agent.url = "github:NousResearch/hermes-agent/main";
    hermes-agent.inputs.nixpkgs.follows = "nixpkgs";
    hermes-agent.inputs.flake-parts.follows = "flake-parts";
    hermes-agent.inputs.home-manager.follows = "home-manager";
    # hermes-agent's own pin predates uv2nix 4b59abb2 (stdenv.is* ->
    # stdenv.hostPlatform.is*), whose deprecation warnings it raised on every
    # evaluation; the hermes-agent derivation is identical either way.
    hermes-agent.inputs.uv2nix.follows = "uv2nix";

    uv2nix.url = "github:pyproject-nix/uv2nix";
    uv2nix.inputs.nixpkgs.follows = "nixpkgs";
    uv2nix.inputs.pyproject-nix.follows = "hermes-agent/pyproject-nix";

    catppuccin.url = "github:catppuccin/nix";

    # Pinned to the revs in catppuccin/nix pkgs/sources.json; bump with catppuccin.
    # renovate: datasource=git-refs depName=catppuccin/bottom packageName=https://github.com/catppuccin/bottom currentValue=main
    catppuccin-bottom.url = "github:catppuccin/bottom/eadd75acd0ecad4a58ade9a1d6daa3b97ccec07c";
    catppuccin-bottom.flake = false;
    # renovate: datasource=git-refs depName=catppuccin/starship packageName=https://github.com/catppuccin/starship currentValue=main
    catppuccin-starship.url = "github:catppuccin/starship/5906cc369dd8207e063c0e6e2d27bd0c0b567cb8";
    catppuccin-starship.flake = false;

    nixidy.url = "github:arnarg/nixidy";
    nixidy.inputs.nixpkgs.follows = "nixpkgs";

    nixhelm.url = "github:farcaller/nixhelm";
    nixhelm.inputs.nixpkgs.follows = "nixpkgs";

    # CI doesn't evaluate it (its manifests need IFD), so `just k3d integration`
    # on a workstation is the only check of its module API after a bump.
    easykubenix.url = "github:nixidae/easykubenix";
    easykubenix.flake = false;

    cilium-src.url = "github:cilium/cilium/v1.20.6";
    cilium-src.flake = false;

    step-ca-src.url = "github:smallstep/helm-charts/master";
    step-ca-src.flake = false;

    sops-secrets-operator-src.url = "github:isindir/sops-secrets-operator/0.22.5";
    sops-secrets-operator-src.flake = false;

    argocd-src.url = "github:argoproj/argo-cd/v3.6.7";
    argocd-src.flake = false;

    argocd-helm-src.url = "github:argoproj/argo-helm/argo-cd-10.20.14";
    argocd-helm-src.flake = false;

    gateway-api-src.url = "github:kubernetes-sigs/gateway-api/v1.7.1";
    gateway-api-src.flake = false;
  };

  # allow-import-from-derivation is deliberately unset: with accept-flake-config
  # a value here overrides both the command line and nixbot's NIX_CONFIG.
  #
  # Keep the substituters in sync with modules/lib/caches.nix, which machine modules use.
  nixConfig = {
    extra-substituters = [
      "https://cache.nixos.org"
      "https://nix-community.cachix.org"
      "https://cache.numtide.com?priority=42"
      "https://cache.clan.lol?priority=42"
      "https://cache.scientistexperience.net?priority=45"
      "https://cache.nixos-cuda.org"
      "https://cache.thalheim.io?priority=55"
    ];
    extra-trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "cache.clan.lol-1:3KztgSAB5R1M+Dz7vzkBGzXdodizbgLXGXKXlcQLA28="
      "cache.thalheim.io-1:R7msbosLEZKrxk/lKxf9BTjOOH7Ax3H0Qj0/6wiHOgc="
      "cache.scientistexperience.net-1:N9ZeWasooJLXEwaN+rd4MMyBuGpAtcUAXrEUPBT5cXI="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    ];
  };
}
