# gitea-mq GitHub merge queue for magnetite, beside nixbot.
#
# Credential generator catalog (slots; values populated as marked):
#   - gitea-mq-github-app-secret-key/key.pem: manual `clan vars set` (GitHub App PEM key)
#   - gitea-mq-github-webhook-secret/secret: generated with `openssl rand -hex 32`
# Both files retain root ownership and mode 0400: systemd loads them through
# LoadCredential before the dynamic user exists. Naming that transient user
# as a file owner would fail activation. Both restart the unit on rotation
# because systemd snapshots credentials at start. The service pushes the
# webhook URL and secret to the App at startup; the PEM must be supplied.
#
# Coexistence constraints:
#   - Peer authentication over /run/postgresql couples the unit name, dynamic
#     user name, and PostgreSQL role name: all must remain gitea-mq.
#   - The loopback listener uses 8092 because LiveKit's JWT service already
#     binds the upstream default port 8080 (modules/nixos/matrix.nix).
#   - hideRefFromClients stays false: its default on this host would inject
#     an ExecStartPre into the local Gitea unit, which this GitHub queue does
#     not use.
#
# The original G2 edit added nixbot/nix-eval beside nixbot/nix-build; the
# operator later added nixbot/effects so landing waits for effects to finish.
# gitea-mq prefers the non-empty forge-required list, so requiredChecks below
# is an inactive fallback for vanixiets and the gate of a repository whose plan
# offers no rulesets. It holds all three contexts for both, since an empty
# forge list must not silently weaken the landing gate, and orbifold/commits,
# which only sciexp/orbifold gets: vanixiets does not wait for it, and with an
# empty forge list would land nothing until its ruleset is back.
# Pull-request and batch builds, where effects are gated off, still post
# nixbot/effects: they build the dependencies of every gated onPush effect
# and every onEvent/onSchedule effect as checks (nixbot effect_checks.py
# `discover_checks`). The flake must keep a non-empty effect set, or that
# context is never posted and landing blocks.
# With Administration write, startup setup adds its own second ruleset named
# gitea-mq carrying only the queue's context, and adds the App as a bypass
# actor on ours. The App holds Administration read, so setup only warns, and a
# new ruleset on main needs the App added by hand as a bypass actor. A patch
# asks GitHub which rulesets apply to the default branch and to the queue's
# gitea-mq/ merge branches and adds the bypass to those alone, leaving the
# deploy rulesets as they are; it never removes the App from a ruleset.
# Who may reach the queue's page and which request of GitHub's passes is in
# flake.fleet.webServices (lib/web-services.nix). The queue's check on a pull
# request links to the page, so outside the mesh that link shows the refusal.
# github.repos adds repositories to the installations; github.allowedOwners
# filters them. Owners match whole and without regard to case, and an empty
# list serves every installation. Of a listed owner the queue serves every
# repository the App is installed on, whether github.repos names it or not, so
# the App is installed on the repositories below alone. One it is not yet
# installed on waits without disturbing the others and is taken up on GitHub's
# installation event. An owner missing from the list stops the
# queue for its repositories while the service stays up, so the assertions
# below refuse an empty list and a listed repository of an unlisted owner.
{
  flake.modules.nixos.gitea-mq =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    let
      listen = "127.0.0.1:8092";
      domain = "mq.scientistexperience.net";
      gen = config.vanixiets.secrets;
    in
    {
      vanixiets.secrets.gitea-mq-github-app-secret-key = {
        files."key.pem".restartUnits = [ "gitea-mq.service" ];
        script = ''
          echo "gitea-mq GitHub App private key: populate via clan vars set" >&2
          exit 1
        '';
      };

      vanixiets.secrets.gitea-mq-github-webhook-secret = {
        files."secret".restartUnits = [ "gitea-mq.service" ];
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          openssl rand -hex 32 > "$out/secret"
        '';
      };

      services.gitea-mq = {
        enable = true;
        externalUrl = "https://${domain}";
        listenAddr = listen;
        hideRefFromClients = false;
        github = {
          appId = 4875422;
          privateKeyFile = gen.gitea-mq-github-app-secret-key.files."key.pem".path;
          webhookSecretFile = gen.gitea-mq-github-webhook-secret.files."secret".path;
          repos = [
            "cameronraysmith/vanixiets"
            "sciexp/orbifold"
          ];
          allowedOwners = [
            "cameronraysmith"
            "sciexp"
          ];
        };
        batchMax = 20;
        skipQueueIfUpToDate = true;
        requiredChecks = [
          "nixbot/nix-eval"
          "nixbot/nix-build"
          "nixbot/effects"
          "orbifold/commits"
        ];
        # Settle window (local patch): wait 15 s after the newest enqueue
        # before forming a batch, capped at 2 min from the oldest. Unpatched,
        # batch 120 formed 1.4 s after the first of four serial enqueues
        # (members=1), costing the other three a second full CI run.
        # Queue records (local patch, applies on top of it): the enqueue
        # line gains the head commit, and each batch member and each exit is
        # journalled once its write has committed, for the devloop.mq_event
        # receiver; its Go tests compare the lines with the receiver's grep,
        # and -v puts their names in the build log.
        # Ruleset bypass scope (local patch): the App adds itself only to the
        # rulesets GitHub's rules-for-branch endpoint lists for the default
        # branch or a gitea-mq/ merge branch; a failed lookup adds nothing.
        # It reads the rulesets only at start, so a new default-branch ruleset
        # gains the bypass at the next gitea-mq restart. No ruleset targets
        # gitea-mq/ branches yet, so that lookup is unobserved live: whoever
        # adds one reads rules/branches/gitea-mq/batch/1 once and checks that
        # it lists the new ruleset.
        # Mirror test (local patch, adds a test only): upstream mirrors a
        # check only while its batch is testing but does not test the
        # up-to-date singleton that skipQueueIfUpToDate lands here.
        # Plan without rules (local patch): GitHub refuses rulesets and branch
        # protection for a private repository on the Free plan, and there
        # requiredChecks above are what a pull request must pass, said once
        # per start in the log. Only that one refusal, compared word for word,
        # counts; any other failed lookup still queues nothing. GitHub itself
        # then holds nobody back from pushing to that default branch.
        # Late install test (local patch, adds a test only): the queue serves
        # one repository while the App is not installed at the other's owner,
        # and takes that one up without a restart.
        # Main read (local patch): on its poll loop, at most every 14 min, the
        # queue logs the commit GitHub names as each repository's main, for
        # the devloop.main_head receiver and MainNotJudged. One request gives
        # the commit and its message; it needs the Contents read the App has
        # anyway. A failed or hanging read is logged and given up after 30 s.
        # Upstream's TestRemoveCleansUpMergeBranchesAndDBEntries races the
        # poller's first poll: a build that fails on it alone is rerun.
        package = options.services.gitea-mq.package.default.overrideAttrs (old: {
          patches = (old.patches or [ ]) ++ [
            ./gitea-mq-batch-settle.patch
            ./gitea-mq-queue-records.patch
            ./gitea-mq-ruleset-bypass-scope.patch
            ./gitea-mq-mirror-test.patch
            ./gitea-mq-plan-without-rules.patch
            ./gitea-mq-late-install-test.patch
            ./gitea-mq-main-read.patch
          ];
          checkFlags = (old.checkFlags or [ ]) ++ [ "-v" ];
        });
      };

      systemd.services.gitea-mq.environment = {
        GITEA_MQ_BATCH_SETTLE = "15s";
        GITEA_MQ_BATCH_SETTLE_MAX = "2m";
      };

      services.postgresql = {
        ensureDatabases = [ "gitea-mq" ];
        ensureUsers = [
          {
            name = "gitea-mq";
            ensureDBOwnership = true;
          }
        ];
      };

      services.nginx.virtualHosts.${domain} = {
        forceSSL = true;
        enableACME = true;
        locations = {
          "/".proxyPass = "http://${listen}";
          # Whoever scrapes them does so on the host, at the listener.
          "= /metrics".return = "404";
        };
      };

      assertions =
        let
          cfg = config.services.gitea-mq;
          adr = "docs/notes/development/version-control/adr-substitution-first-rollup-landing.md R11";
        in
        [
          {
            assertion = cfg.batchMax == 20;
            message = "services.gitea-mq.batchMax must be 20 (flake-update waves with unlimited bisection; landing fast-forwards the target to the exact tested batch SHA) per ${adr}";
          }
          {
            assertion = cfg.github.allowedOwners != [ ];
            message = "services.gitea-mq.github.allowedOwners must name the owners the queue serves: an empty list serves every installation of the App";
          }
          {
            assertion = lib.all (
              repo:
              lib.elem (lib.toLower (lib.head (lib.splitString "/" repo))) (
                map lib.toLower cfg.github.allowedOwners
              )
            ) cfg.github.repos;
            message = "services.gitea-mq.github.allowedOwners must include the owner of every repository in github.repos, or the queue stops for that repository";
          }
          {
            assertion = cfg.skipQueueIfUpToDate == true;
            message = "services.gitea-mq.skipQueueIfUpToDate must be true per ${adr}";
          }
          {
            assertion =
              cfg.requiredChecks == [
                "nixbot/nix-eval"
                "nixbot/nix-build"
                "nixbot/effects"
                "orbifold/commits"
              ];
            message = "services.gitea-mq.requiredChecks must be exactly nixbot/nix-eval, nixbot/nix-build, and nixbot/effects, which the authoritative ruleset requires, and orbifold/commits, or the fallback is weaker than the gate it stands in for per ${adr}";
          }
          {
            assertion = !(config.systemd.services.gitea-mq.environment ? GITEA_MQ_MERGE_LABEL);
            message = "GITEA_MQ_MERGE_LABEL must not be set on gitea-mq.service; the upstream default merge-queue is the pinned value per ${adr}";
          }
        ];
    };

  flake.secretRotation.secrets = {
    "vars:gitea-mq-github-app-secret-key" = {
      origin = "issued";
      place = "github-cameron";
      procedure = "reissue-set";
      class = "app-key";
      overlap = true;
    };
    "vars:gitea-mq-github-webhook-secret" = {
      origin = "generated";
      place = "github-cameron";
      procedure = "regenerate-and-mirror";
      class = "webhook";
    };
  };
}
