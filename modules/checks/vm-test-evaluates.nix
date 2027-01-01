# checks.x86_64-linux.vm-test-evaluates-<name>: the runtime test
# vmTests.x86_64-linux.<name> evaluates.
#
# nixbot evaluates and builds one attribute, `checks` (nixbot.toml), so without
# these the runtime tests are evaluated only by the weekly
# enormous-tests.service on pyrite and on demand. Each check is a text file
# holding one test's drvPath with the string context discarded: evaluating it
# instantiates that test, with nixbot's settings (import-from-derivation off),
# and building it builds nothing of the test. A test that does not evaluate
# fails its own check's evaluation, and the error names it ("while evaluating
# vmTests.x86_64-linux.<name>").
#
# One check per test keeps each evaluator worker to one test's evaluation; a
# single attribute forcing every test held them all in one worker, about
# 12.3 GiB under iets on magnetite on 2026-11-27, against nixbot's 3072 MiB
# per-worker share.
#
# The names come from vmTests' key set, which depends only on literals and
# `system`, so no test is evaluated to compute them. testSizes.checks lists
# them literally, those of a cluster in modules/clusters/<name>/tests/; checks.x86_64-linux.test-size-classes fails when a test has
# no entry here or an entry names no test.
{ lib, ... }:
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        vm-test-evaluates-alert-rule-sql.class = "small";
        vm-test-evaluates-books.class = "small";
        vm-test-evaluates-caddy-root-from-vars.class = "small";
        vm-test-evaluates-devloop-ingest.class = "small";
        vm-test-evaluates-devloop-ingest-flow.class = "small";
        vm-test-evaluates-devloop-ingest-reconcile.class = "small";
        vm-test-evaluates-fleet-convergence.class = "small";
        vm-test-evaluates-fleet-convergence-logins.class = "small";
        vm-test-evaluates-fleet-convergence-returns.class = "small";
        vm-test-evaluates-fleet-deployer.class = "small";
        vm-test-evaluates-fleet-alert-switch = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-fleet-ingress.class = "small";
        vm-test-evaluates-observability-notify-line = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-fleet-ingress-login-fingerprint-uncaptured.class = "small";
        vm-test-evaluates-fleet-ingress-outage.class = "small";
        vm-test-evaluates-gitea-mq-reach.class = "small";
        vm-test-evaluates-gitea-sign-in = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-greptimedb-oom-order.class = "small";
        vm-test-evaluates-greptimedb-pipeline.class = "small";
        vm-test-evaluates-greptimedb-rollback.class = "small";
        vm-test-evaluates-headscale = {
          class = "small";
          measured = false;
        };
        vm-test-evaluates-homepage-kept = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-host-sampler.class = "small";
        vm-test-evaluates-kanidm-backup-restore = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-log-addresses = {
          class = "small";
          measured = false;
        };
        vm-test-evaluates-log-addresses-unfiltered = {
          class = "small";
          measured = false;
        };
        vm-test-evaluates-matrix-public-paths.class = "small";
        vm-test-evaluates-mglru-off = {
          class = "small";
          measured = false;
        };
        vm-test-evaluates-nix-build-groups = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-nixbot-restart = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-ntfy-restart = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-omnigent-worker-isolation.class = "small";
        vm-test-evaluates-omnigraph-local-root.class = "small";
        vm-test-evaluates-omnigraph-seed.class = "small";
        vm-test-evaluates-omnigraph-state-directory-transitions.class = "small";
        vm-test-evaluates-perses-greptimedb.class = "small";
        vm-test-evaluates-postgresql-backup-restore.class = "small";
        vm-test-evaluates-postgresql-backup-restore-prepare-starts-no-dumps.class = "small";
        vm-test-evaluates-rauthy-backup-restore = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-rauthy.class = "small";
        vm-test-evaluates-rauthy-mesh.class = "small";
        vm-test-evaluates-record-files = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-renovate-token.class = "small";
        vm-test-evaluates-service-files-backup-restore.class = "small";
        vm-test-evaluates-shared-reference-tree.class = "small";
        vm-test-evaluates-shared-reference-tree-broken-control.class = "small";
        vm-test-evaluates-shared-reference-tree-group-writable.class = "small";
        vm-test-evaluates-shared-reference-tree-migration.class = "small";
        vm-test-evaluates-sshd-declared-keys.class = "small";
        vm-test-evaluates-sshd-declared-keys-without-base-part.class = "small";
        vm-test-evaluates-sshd-declared-keys-without-gitea-block.class = "small";
        vm-test-evaluates-tincr-mesh.class = "small";
        vm-test-evaluates-tincr-mesh-partition.class = "small";
        vm-test-evaluates-tincr-mesh-partition-no-mesh-hosts.class = "small";
        vm-test-evaluates-totum-stage = {
          class = "medium";
          measured = false;
        };
        vm-test-evaluates-tuwunel-server-name-guard.class = "small";
        vm-test-evaluates-unclean-boot-hold.class = "small";
        vm-test-evaluates-web-reach.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") (
        lib.mapAttrs' (
          name: test:
          lib.nameValuePair "vm-test-evaluates-${name}" (
            pkgs.writeText "vm-test-evaluates-${name}" (
              builtins.addErrorContext "while evaluating vmTests.${system}.${name} (checks.${system}.vm-test-evaluates-${name})" (
                builtins.unsafeDiscardStringContext test.drvPath
              )
            )
          )
        ) config.vmTests
      );
    };
}
