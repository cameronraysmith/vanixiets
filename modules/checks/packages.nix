# Per-package build-realization checks.
#
# Mic92-style mapAttrs' over self'.packages with a blacklist for entries
# that are already covered under another check name, are intentional
# effect-input-wires (impure pushes), or are thin upstream re-packages
# fully cache-resident on cache.nixos.org without first-party patches.
#
# Naming: package-${n} (category prefix; ecosystem standard per mic92,
# clan-infra). No vanixiets- prefix (provenance is implicit via repo).
{ lib, ... }:
{
  perSystem =
    { self', system, ... }:
    let
      blacklist = [
        # evaluation needs import-from-derivation
        "k8s-manifests-local-json"
        "k8s-manifests-local-k3d-json"
        # already exposed under existing check names
        "fdContainer-aarch64"
        "fdContainer-x86_64"
        "rgContainer-aarch64"
        "rgContainer-x86_64"
        # built by checks.x86_64-linux.skills-marketplace-drift only; its output
        # does not depend on the platform (design D8, skills-single-source-marketplaces)
        "skills-marketplace"
        # run by checks.x86_64-linux.skills-spec-conformance, whose output names
        # it so that the check's upload carries it to the cache
        # (skills-single-source-marketplaces D15)
        "skill-validator"
        # intentional effect-input-wires (impure ghcr.io push)
        "fdManifest"
        "fdManifest-aarch64"
        "fdManifest-x86_64"
        "rgManifest"
        "rgManifest-aarch64"
        "rgManifest-x86_64"
        # thin upstream re-package, fully cache-resident on cache.nixos.org
        "nix-fast-build"
      ];

      filtered = lib.filterAttrs (n: _v: !(builtins.elem n blacklist)) self'.packages;
    in
    {
      # A large package build shares one reason (design D6).
      testSizes.checks =
        let
          packageBuild = "a package check is the package's own build: it cannot be split, it reruns only when the package's inputs change, and a host closure that includes the package needs the same build";
          onStibnite = "stibnite builds at background priority, where a build of many short processes or small files takes several times as long as on the Linux builder";
        in
        {
          x86_64-linux = {
            apm-deps.class = "small";
            package-advance-deploy.class = "small";
            package-agent-context-sizes = {
              class = "medium";
              measured = false;
            };
            package-agent-plugins-cloudflare.class = "small";
            package-agent-plugins-dagster-skills.class = "small";
            package-agent-plugins-duckdb-skills.class = "small";
            package-agent-plugins-huggingface-skills.class = "small";
            package-agent-plugins-ouroboros.class = "small";
            package-alert-judgment = {
              class = "medium";
              measured = false;
            };
            package-apm-context-compile.class = "small";
            package-apm-skills-compose.class = "small";
            package-apm-skills-index.class = "small";
            package-atomic = {
              class = "large";
              reason = packageBuild;
            };
            package-atuin-format.class = "small";
            package-bun-deps.class = "small";
            package-buzz-cli = {
              class = "large";
              reason = packageBuild;
            };
            package-buzz-git-credential-nostr.class = "medium";
            package-buzz-git-sign-nostr.class = "medium";
            package-buzz-source.class = "small";
            package-carly-memory-sync.class = "small";
            package-carly-sessions-copy = {
              class = "medium";
              measured = false;
            };
            package-clan-cli.class = "small";
            package-chosen-build.class = "small";
            package-clan-update-ask.class = "small";
            package-claude-cloud-session.class = "small";
            package-claude-code.class = "small";
            package-claude-sandbox-setup.class = "small";
            package-cluster-test = {
              class = "medium";
              measured = false;
            };
            package-cluster-from-git-files = {
              class = "medium";
              reason = "it starts k3s to judge the objects: 16 s and about 500 MB of memory on Pyrite; no run of nixbot's yet";
              measured = false;
            };
            package-cluster-local-files = {
              class = "medium";
              reason = "it starts k3s to judge the objects: 19 s and about 500 MB of memory on Pyrite; no run of nixbot's yet";
              measured = false;
            };
            package-comin.class = "small";
            package-comin-idle-wait.class = "small";
            package-comment-gate.class = "small";
            package-dbt-fusion.class = "small";
            package-deno-fmt.class = "small";
            package-dependency-sources.class = "small";
            package-deploy-record-append.class = "small";
            package-devloop-classify-builds.class = "small";
            package-docs-diagrams.class = "small";
            package-export-record = {
              class = "medium";
              measured = false;
            };
            package-find-reference-pdf.class = "small";
            package-fleet-converge-gate.class = "small";
            package-fleet-converge-health.class = "small";
            package-deploy-request-record = {
              class = "medium";
              measured = false;
            };
            package-fleet-records-run = {
              class = "medium";
              measured = false;
            };
            package-fleet-records = {
              class = "medium";
              measured = false;
            };
            package-fleet-deploy-request.class = "small";
            package-fleet-deploy-watch.class = "small";
            package-fleet-repair.class = "small";
            package-flux-web-ui = {
              class = "medium";
              measured = false;
            };
            package-gh-queue-open-prs.class = "small";
            package-ghq-shared.class = "small";
            package-ghq-sync.class = "small";
            package-git-xet.class = "small";
            package-golem-binary.class = "small";
            package-greptimedb-bin.class = "small";
            package-greptimedb-renumbered = {
              class = "medium";
              measured = false;
            };
            package-herdr-path-picker.class = "small";
            package-hindsight.class = "small";
            package-home-package-names.class = "small";
            package-host-sampler = {
              class = "medium";
              measured = false;
            };
            package-ic-wasm-bin.class = "small";
            package-icp-cli-bin.class = "small";
            package-impressive.class = "small";
            package-ironstar-instance = {
              class = "medium";
              measured = false;
            };
            package-justfile-reference.class = "small";
            package-join-effect-secrets.class = "small";
            package-k3d-cluster-config.class = "small";
            package-key-table.class = "small";
            package-langfuse-cli.class = "small";
            package-lean-language-server.class = "small";
            package-likec4.class = "medium";
            package-linear-cli.class = "small";
            package-live-voice-bridge.class = "small";
            package-login-envelope-fingerprints = {
              class = "medium";
              measured = false;
            };
            package-markdown-tree-parser.class = "small";
            package-mergify-cli-bin.class = "small";
            package-mops-bin.class = "small";
            package-moshi-hook.class = "small";
            package-nix-eval-locked.class = "small";
            package-nix-sandbox-reaper = {
              class = "medium";
              measured = false;
            };
            package-nix-store-relief = {
              class = "medium";
              measured = false;
            };
            package-nixidy.class = "small";
            package-ntfy-send.class = "small";
            package-omnigent.class = "medium";
            package-omnigent-worker-login.class = "small";
            package-omnigraph.class = "small";
            package-omnigraph-cookbooks.class = "small";
            package-omnigraph-studio.class = "small";
            package-omp-browser-relay-extension.class = "small";
            package-omp-fastembed-runtime.class = "small";
            package-ouroboros.class = "small";
            package-ovnfs.class = "small";
            package-perses-bin.class = "small";
            package-pi-acp.class = "medium";
            package-pi-agent-extensions.class = "small";
            package-pi-openai-server-compaction.class = "small";
            package-pi-vim.class = "small";
            package-playwright-cli.class = "small";
            package-private-forge = {
              class = "small";
              measured = false;
            };
            package-propose-published = {
              class = "medium";
              measured = false;
            };
            package-prose-findings = {
              class = "medium";
              measured = false;
            };
            package-prose-gate = {
              class = "medium";
              measured = false;
            };
            package-pull-request-notes.class = "small";
            package-sign-in-refusals = {
              class = "small";
              measured = false;
            };
            package-tag-push-probe = {
              class = "medium";
              measured = false;
            };
            package-queue-delivery-probe = {
              class = "medium";
              measured = false;
            };
            package-quarto-bin.class = "small";
            package-rauthy = {
              class = "large";
              reason = "${packageBuild}; 12 min 21 s on Magnetite on 2026-12-25 (design D11 of add-rauthy-sign-in-server)";
              measured = false;
            };
            package-rauthy-instance = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption = {
              class = "medium";
              measured = false;
            };
            package-realize-pin.class = "small";
            package-reclaim-recorder.class = "small";
            package-record-kernel-module-sources.class = "small";
            package-regenerate-nixkube.class = "small";
            package-release-deploy = {
              class = "medium";
              measured = false;
            };
            package-release-record = {
              class = "medium";
              measured = false;
            };
            package-renovate.class = "medium";
            package-renovate-preview.class = "small";
            package-repo-sync.class = "small";
            package-sandbox-setup.class = "small";
            package-secret-rotation-report.class = "small";
            package-seed-age-key.class = "small";
            package-ssh-sk.class = "small";
            package-stack-land.class = "small";
            package-vanixiets-root = {
              class = "small";
              measured = false;
            };
            package-stencil-tern = {
              class = "medium";
              measured = false;
            };
            package-terraform.class = "small";
            package-terraform-from-main.class = "small";
            package-test-account-reset.class = "small";
            package-test-account-shell.class = "small";
            package-tincapp-network-pixel11.class = "small";
            package-tincapp-network-pixel7.class = "small";
            package-tmux-command-palette.class = "small";
            package-transcribe-audio = {
              class = "medium";
              measured = false;
            };
            package-turso = {
              class = "large";
              reason = packageBuild;
              measured = false;
            };
            package-uncomment-bin.class = "small";
            package-unclean-boot-guard = {
              class = "medium";
              measured = false;
            };
            package-update-package.class = "small";
            package-vanixiets-activate.class = "small";
            package-vanixiets-check.class = "small";
            package-vanixiets-docs.class = "small";
            package-vanixiets-docs-deps.class = "medium";
            package-vanixiets-docs-payload.class = "small";
            package-vanixiets-publish.class = "small";
            package-vanixiets-secrets.class = "small";
            package-veil = {
              class = "large";
              reason = packageBuild;
              measured = false;
            };
            package-web-reach-probe = {
              class = "medium";
              measured = false;
            };
            package-wifi-link-watchdog.class = "small";
            package-with-sops-identity.class = "small";
            package-worktrunk-bin.class = "small";
            package-would-build = {
              class = "medium";
              measured = false;
            };
            package-xsra.class = "medium";
            package-zeditor.class = "small";
            package-zen-profile-guard.class = "small";
          };
          aarch64-darwin = {
            package-advance-deploy.class = "small";
            package-agent-context-sizes = {
              class = "medium";
              measured = false;
            };
            package-agent-plugins-cloudflare.class = "small";
            package-agent-plugins-dagster-skills.class = "small";
            package-agent-plugins-duckdb-skills.class = "small";
            package-agent-plugins-huggingface-skills.class = "small";
            package-agent-plugins-ouroboros.class = "small";
            package-alert-judgment = {
              class = "medium";
              measured = false;
            };
            package-apm-context-compile.class = "small";
            package-apm-skills-compose.class = "medium";
            package-apm-skills-index.class = "small";
            package-atomic = {
              class = "large";
              reason = "${packageBuild}; it copies, patches and rebuilds an npm dependency tree, and ${onStibnite}";
            };
            package-atuin-format.class = "small";
            package-bun-deps.class = "small";
            package-buzz-cli = {
              class = "large";
              reason = packageBuild;
            };
            package-buzz-git-credential-nostr = {
              class = "large";
              reason = packageBuild;
            };
            # boundary: runs of 946, 905, 844, 938 s straddle 900 s, so large
            # and on the gate until stage 5's rule decides on three fresh runs
            package-buzz-git-sign-nostr = {
              class = "large";
              reason = packageBuild;
            };
            package-buzz-source.class = "small";
            package-carly-memory-sync.class = "small";
            package-carly-sessions-copy = {
              class = "medium";
              measured = false;
            };
            package-clan-cli.class = "small";
            package-chosen-build.class = "small";
            package-clan-update-ask.class = "small";
            package-claude-cloud-session.class = "small";
            package-claude-code.class = "medium";
            package-claude-sandbox-setup.class = "small";
            package-cluster-test = {
              class = "medium";
              measured = false;
            };
            package-comin.class = "medium";
            package-comin-idle-wait.class = "small";
            package-comment-gate.class = "small";
            package-darwin-vm-test.class = "medium";
            package-dbt-fusion.class = "medium";
            package-deno-fmt.class = "small";
            package-dependency-sources.class = "medium";
            package-deploy-record-append.class = "small";
            package-devloop-classify-builds.class = "small";
            package-docs-diagrams.class = "small";
            package-export-record = {
              class = "medium";
              measured = false;
            };
            package-find-reference-pdf.class = "small";
            package-fleet-converge-gate.class = "small";
            package-fleet-converge-health.class = "medium";
            package-deploy-request-record = {
              class = "medium";
              measured = false;
            };
            package-fleet-records-run = {
              class = "medium";
              measured = false;
            };
            package-fleet-records = {
              class = "medium";
              measured = false;
            };
            package-fleet-deploy-request.class = "small";
            package-fleet-deploy-watch.class = "small";
            package-fleet-repair.class = "small";
            package-gh-queue-open-prs.class = "small";
            package-ghq-shared.class = "small";
            package-ghq-sync.class = "small";
            package-git-xet.class = "medium";
            package-golem-binary = {
              class = "large";
              reason = packageBuild;
            };
            package-herdr-path-picker.class = "small";
            package-hindsight.class = "medium";
            package-home-package-names.class = "small";
            package-ic-wasm-bin.class = "small";
            package-icp-cli-bin.class = "small";
            package-impressive.class = "medium";
            package-justfile-reference.class = "small";
            package-join-effect-secrets.class = "small";
            package-k3d-cluster-config.class = "medium";
            package-key-table.class = "small";
            package-langfuse-cli.class = "small";
            package-lean-language-server.class = "small";
            # Past 900 s it leaves the Mac's required checks, and the package
            # still builds on x86_64-linux, unless its build is made shorter.
            package-likec4 = {
              class = "large";
              reason = "${packageBuild}; it installs a pnpm workspace twice and bundles it with turbo, and ${onStibnite}";
            };
            package-linear-cli.class = "small";
            package-live-voice-bridge.class = "medium";
            package-login-envelope-fingerprints = {
              class = "medium";
              measured = false;
            };
            package-markdown-tree-parser.class = "medium";
            package-mergify-cli-bin.class = "small";
            package-mops-bin.class = "small";
            package-moshi-hook.class = "small";
            package-nix-eval-locked.class = "small";
            package-nix-store-fseventsd.class = "small";
            package-nixidy.class = "medium";
            package-ntfy-send.class = "medium";
            package-omnigent = {
              class = "large";
              reason = "${packageBuild}; it compiles a Rust extension and builds several Python packages, and ${onStibnite}";
            };
            package-omnigent-worker-login.class = "medium";
            package-omnigraph.class = "medium";
            package-omnigraph-cookbooks.class = "small";
            package-omnigraph-studio.class = "small";
            package-omp-browser-relay-extension.class = "small";
            package-ouroboros.class = "medium";
            package-ovnfs.class = "medium";
            package-perses-bin.class = "medium";
            package-pi-acp.class = "medium";
            package-pi-agent-extensions.class = "medium";
            package-pi-openai-server-compaction.class = "medium";
            package-pi-vim.class = "small";
            package-playwright-cli.class = "medium";
            package-private-forge = {
              class = "small";
              measured = false;
            };
            package-propose-published = {
              class = "medium";
              measured = false;
            };
            package-prose-findings = {
              class = "medium";
              measured = false;
            };
            package-prose-gate = {
              class = "medium";
              measured = false;
            };
            package-pull-request-notes.class = "small";
            package-tag-push-probe = {
              class = "medium";
              measured = false;
            };
            package-queue-delivery-probe = {
              class = "medium";
              measured = false;
            };
            package-quarto-bin.class = "medium";
            package-radicle-desktop.class = "medium";
            package-reader-reencryption = {
              class = "medium";
              measured = false;
            };
            package-realize-pin.class = "medium";
            package-record-kernel-module-sources.class = "small";
            package-regenerate-nixkube.class = "small";
            package-release-deploy = {
              class = "medium";
              measured = false;
            };
            package-release-record = {
              class = "medium";
              measured = false;
            };
            package-renovate-preview.class = "medium";
            package-repo-sync.class = "medium";
            package-sandbox-setup.class = "small";
            package-secret-rotation-report.class = "medium";
            package-seed-age-key.class = "medium";
            package-ssh-sk.class = "medium";
            package-stack-land.class = "medium";
            package-vanixiets-root = {
              class = "small";
              measured = false;
            };
            package-tart-guest-agent.class = "medium";
            package-terraform.class = "small";
            package-terraform-from-main.class = "small";
            package-test-account-reset.class = "small";
            package-test-account-reset-gate.class = "small";
            package-test-account-shell.class = "small";
            package-tincapp-network-pixel11.class = "small";
            package-tincapp-network-pixel7.class = "small";
            package-tmux-command-palette.class = "medium";
            package-transcribe-audio = {
              class = "medium";
              measured = false;
            };
            package-turso = {
              class = "large";
              reason = packageBuild;
              measured = false;
            };
            package-uncomment-bin.class = "small";
            package-update-package.class = "small";
            package-vanixiets-activate.class = "small";
            package-vanixiets-check.class = "medium";
            package-vanixiets-docs.class = "medium";
            package-vanixiets-docs-deps.class = "medium";
            package-vanixiets-docs-payload.class = "small";
            package-vanixiets-publish.class = "small";
            package-vanixiets-secrets.class = "medium";
            package-web-reach-probe = {
              class = "medium";
              measured = false;
            };
            package-wifi-link-watchdog.class = "small";
            package-with-sops-identity.class = "small";
            package-worktrunk-bin.class = "medium";
            package-would-build = {
              class = "medium";
              measured = false;
            };
            package-xsra = {
              class = "large";
              reason = packageBuild;
            };
            package-zeditor.class = "small";
            package-zen-profile-guard.class = "medium";
          };
        }
        .${system} or { };
      checks =
        lib.mapAttrs' (n: lib.nameValuePair "package-${n}") filtered
        # The compose copies its remote dependencies from this fixed-output
        # derivation at build time only, so no package's upload carries it; one
        # path on every system, exposed once.
        // lib.optionalAttrs (system == "x86_64-linux") {
          apm-deps = self'.packages.apm-skills-compose.deps;
        };
    };
}
