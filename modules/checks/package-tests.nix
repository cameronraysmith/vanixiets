# Per-package passthru.tests build-realization checks.
#
# Exposes each declared pkg.passthru.tests.<tname> as
# package-${pname}-test-${tname}. Notably exercises vanixiets-docs's unit,
# linkcheck, e2e, e2e-report and negative-control test set. e2e-report exposes
# cacheable evidence to nixbot independently of the mandatory e2e verdict; a
# report artifact alone is not a passing test.
#
# The package and test names are declared here rather than read from
# self'.packages, so the check names are static: computing them never
# evaluates a package. Every check's value asserts that the declaration
# matches the passthru.tests of every package outside the blacklist, so adding,
# removing or renaming a test fails each package test until this declaration is
# updated. The packages.nix-shaped blacklist holds entries already exposed
# under another check name or intentional effect-input-wires.
{ lib, ... }:
{
  perSystem =
    { self', system, ... }:
    let
      declared = {
        alert-judgment = [ "unit" ];
        apm-skills-compose = [ "lock-filter" ];
        atomic = [ "help" ];
        carly-memory-sync = [ "integration" ];
        carly-sessions-copy = [ "integration" ];
        chosen-build = [ "cases" ];
        comment-gate = [ "self-test" ];
        prose-gate = [ "self-test" ];
        deploy-request-record = [ "unit" ];
        find-reference-pdf = [
          "matching"
          "skill"
        ];
        fleet-records = [ "unit" ];
        fleet-records-run = [ "unit" ];
        gh-queue-open-prs = [ "cases" ];
        ghq-shared = [
          "acl"
          "handler"
          "handler-boundary"
          "handler-history"
          "wrapper"
        ];
        join-effect-secrets = [ "unit" ];
        live-voice-bridge = [ "unit" ];
        ntfy-send = [
          "tls-verification"
          "token-transport"
        ];
        pi-acp = [ "initialize" ];
        playwright-cli = [ "smoke" ];
        pull-request-notes = [ "integration" ];
        reader-reencryption = [
          "apply-public-halves"
          "compare-reencrypted"
          "reencrypt-all"
          "replace-keys-and-reencrypt"
          "replace-machine-key"
          "unset-leaf"
        ];
        secret-rotation-report = [ "unit" ];
        stack-land = [ "integration" ];
        terraform-from-main = [ "integration" ];
        transcribe-audio = [ "unit" ];
        vanixiets-root = [ "directories" ];
        vanixiets-docs = [
          "e2e"
          "e2e-action-negative-control"
          "e2e-negative-control"
          "e2e-report"
          "e2e-runner-controls"
          "e2e-topology-negative-control"
          "e2e-webkit-negative-control"
          "linkcheck"
          "typecheck"
          "unit"
        ];
        vanixiets-publish = [ "self-test" ];
        with-sops-identity = [ "integration" ];
      }
      # Packaged for x86_64-linux only.
      // lib.optionalAttrs (system == "x86_64-linux") {
        renovate = [ "version" ];
        veil = [
          "example"
          "large-list"
          "lists"
          "mutants"
        ];
        sign-in-refusals = [ "counts" ];
      }
      # pkgs/by-name/tart-guest-agent is packaged for aarch64-darwin only.
      // lib.optionalAttrs (system == "aarch64-darwin") {
        tart-guest-agent = [ "closure" ];
      };

      # Tests of repository files alone, whose verdict no system changes; the
      # package keeps them on every system.
      linuxOnly = {
        vanixiets-docs = [ "typecheck" ];
        deploy-request-record = [ "unit" ];
        fleet-records = [ "unit" ];
        fleet-records-run = [ "unit" ];
      };
      gated =
        if system == "x86_64-linux" then
          declared
        else
          lib.mapAttrs (pname: lib.subtractLists (linuxOnly.${pname} or [ ])) declared;

      blacklist = [
        "k8s-manifests-local-json"
        "k8s-manifests-local-k3d-json"
        "fdContainer-aarch64"
        "fdContainer-x86_64"
        "rgContainer-aarch64"
        "rgContainer-x86_64"
        "fdManifest"
        "fdManifest-aarch64"
        "fdManifest-x86_64"
        "rgManifest"
        "rgManifest-aarch64"
        "rgManifest-x86_64"
        "nix-fast-build"
      ];

      actual = lib.filterAttrs (_: tests: tests != [ ]) (
        lib.mapAttrs (_: pkg: builtins.attrNames (pkg.passthru.tests or { })) (
          lib.filterAttrs (n: _: !(builtins.elem n blacklist)) self'.packages
        )
      );

      declarationMatches = lib.assertMsg (actual == declared) (
        "modules/checks/package-tests.nix declares ${builtins.toJSON declared} "
        + "but the packages' passthru.tests are ${builtins.toJSON actual}"
      );
    in
    {
      testSizes.checks =
        {
          x86_64-linux = {
            package-alert-judgment-test-unit = {
              class = "medium";
              measured = false;
            };
            package-apm-skills-compose-test-lock-filter = {
              class = "small";
              measured = false;
            };
            package-atomic-test-help.class = "small";
            package-carly-memory-sync-test-integration.class = "small";
            package-carly-sessions-copy-test-integration = {
              class = "medium";
              measured = false;
            };
            package-chosen-build-test-cases = {
              class = "medium";
              measured = false;
            };
            package-comment-gate-test-self-test.class = "small";
            package-deploy-request-record-test-unit = {
              class = "medium";
              measured = false;
            };
            package-find-reference-pdf-test-matching.class = "small";
            package-find-reference-pdf-test-skill.class = "small";
            package-fleet-records-run-test-unit = {
              class = "medium";
              measured = false;
            };
            package-fleet-records-test-unit = {
              class = "medium";
              measured = false;
            };
            package-gh-queue-open-prs-test-cases.class = "small";
            package-ghq-shared-test-acl.class = "small";
            package-ghq-shared-test-handler.class = "small";
            # The cases of an update a shallow boundary blocks.
            package-ghq-shared-test-handler-boundary.class = "small";
            package-ghq-shared-test-handler-history.class = "small";
            package-ghq-shared-test-wrapper.class = "small";
            package-join-effect-secrets-test-unit.class = "small";
            package-live-voice-bridge-test-unit.class = "small";
            package-ntfy-send-test-tls-verification.class = "small";
            package-ntfy-send-test-token-transport.class = "small";
            package-pi-acp-test-initialize.class = "small";
            package-playwright-cli-test-smoke.class = "small";
            package-prose-gate-test-self-test = {
              class = "medium";
              measured = false;
            };
            package-pull-request-notes-test-integration.class = "small";
            package-reader-reencryption-test-apply-public-halves = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-compare-reencrypted = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-reencrypt-all = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-replace-keys-and-reencrypt = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-replace-machine-key = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-unset-leaf = {
              class = "medium";
              measured = false;
            };
            package-renovate-test-version.class = "small";
            package-secret-rotation-report-test-unit.class = "small";
            package-sign-in-refusals-test-counts = {
              class = "small";
              measured = false;
            };
            package-stack-land-test-integration.class = "small";
            package-terraform-from-main-test-integration.class = "small";
            package-vanixiets-root-test-directories = {
              class = "small";
              measured = false;
            };
            package-transcribe-audio-test-unit = {
              class = "medium";
              measured = false;
            };
            package-vanixiets-docs-test-e2e.class = "small";
            package-vanixiets-docs-test-e2e-action-negative-control.class = "small";
            package-vanixiets-docs-test-e2e-negative-control.class = "small";
            package-vanixiets-docs-test-e2e-report.class = "small";
            package-vanixiets-docs-test-e2e-runner-controls.class = "small";
            package-vanixiets-docs-test-e2e-topology-negative-control.class = "small";
            package-vanixiets-docs-test-e2e-webkit-negative-control.class = "small";
            package-vanixiets-docs-test-linkcheck.class = "small";
            package-vanixiets-docs-test-typecheck.class = "small";
            package-vanixiets-docs-test-unit.class = "small";
            package-vanixiets-publish-test-self-test.class = "medium";
            package-veil-test-example = {
              class = "medium";
              measured = false;
            };
            package-veil-test-large-list = {
              class = "medium";
              measured = false;
            };
            package-veil-test-lists = {
              class = "medium";
              measured = false;
            };
            package-veil-test-mutants = {
              class = "medium";
              measured = false;
            };
            package-with-sops-identity-test-integration.class = "small";
          };
          aarch64-darwin = {
            package-alert-judgment-test-unit = {
              class = "medium";
              measured = false;
            };
            package-apm-skills-compose-test-lock-filter = {
              class = "small";
              measured = false;
            };
            package-atomic-test-help.class = "medium";
            package-carly-memory-sync-test-integration.class = "small";
            package-carly-sessions-copy-test-integration = {
              class = "medium";
              measured = false;
            };
            package-chosen-build-test-cases = {
              class = "medium";
              measured = false;
            };
            package-comment-gate-test-self-test.class = "medium";
            package-find-reference-pdf-test-matching.class = "small";
            package-find-reference-pdf-test-skill.class = "small";
            package-gh-queue-open-prs-test-cases.class = "small";
            package-ghq-shared-test-acl.class = "medium";
            package-ghq-shared-test-handler.class = "medium";
            # The cases of an update a shallow boundary blocks.
            package-ghq-shared-test-handler-boundary.class = "medium";
            package-ghq-shared-test-handler-history.class = "medium";
            package-ghq-shared-test-wrapper.class = "small";
            package-join-effect-secrets-test-unit.class = "small";
            package-live-voice-bridge-test-unit.class = "small";
            package-ntfy-send-test-tls-verification.class = "small";
            package-ntfy-send-test-token-transport.class = "medium";
            package-pi-acp-test-initialize.class = "small";
            package-playwright-cli-test-smoke.class = "medium";
            package-prose-gate-test-self-test = {
              class = "medium";
              measured = false;
            };
            package-pull-request-notes-test-integration.class = "medium";
            package-reader-reencryption-test-apply-public-halves = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-compare-reencrypted = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-reencrypt-all = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-replace-keys-and-reencrypt = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-replace-machine-key = {
              class = "medium";
              measured = false;
            };
            package-reader-reencryption-test-unset-leaf = {
              class = "medium";
              measured = false;
            };
            package-secret-rotation-report-test-unit.class = "small";
            package-stack-land-test-integration.class = "medium";
            package-terraform-from-main-test-integration.class = "small";
            package-tart-guest-agent-test-closure.class = "medium";
            package-vanixiets-root-test-directories = {
              class = "small";
              measured = false;
            };
            package-transcribe-audio-test-unit = {
              class = "medium";
              measured = false;
            };
            package-vanixiets-docs-test-e2e.class = "small";
            package-vanixiets-docs-test-e2e-action-negative-control.class = "medium";
            package-vanixiets-docs-test-e2e-negative-control.class = "medium";
            package-vanixiets-docs-test-e2e-report.class = "medium";
            package-vanixiets-docs-test-e2e-runner-controls.class = "medium";
            package-vanixiets-docs-test-e2e-topology-negative-control.class = "medium";
            package-vanixiets-docs-test-e2e-webkit-negative-control.class = "medium";
            package-vanixiets-docs-test-linkcheck.class = "medium";
            package-vanixiets-docs-test-unit.class = "medium";
            package-vanixiets-publish-test-self-test.class = "medium";
            package-with-sops-identity-test-integration.class = "small";
          };
        }
        .${system} or { };
      checks = lib.concatMapAttrs (
        pname: tnames:
        lib.listToAttrs (
          map (
            tname:
            lib.nameValuePair "package-${pname}-test-${tname}" (
              assert declarationMatches;
              self'.packages.${pname}.passthru.tests.${tname}
            )
          ) tnames
        )
      ) gated;
    };
}
