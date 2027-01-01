# nixbot CI service for magnetite, serving the fleet's GitHub repositories.
# It replaced buildbot-nix, which no longer runs anywhere in the fleet.
#
# Credential generator catalog (slots; values populated as marked):
#   - nixbot-github-app-secret-key: manual `clan vars set` (GitHub App PEM key)
#   - nixbot-github-oauth-secret: manual `clan vars set` (OAuth client secret)
#   - nixbot-github-webhook-secret: auto-generated
# Each names nixbot.service in restartUnits because the unit snapshots its
# credentials at start, so a rotation without a restart leaves the running
# service holding the superseded value.
#
# Settings carried over from the period nixbot ran beside buildbot-nix:
#   - github.topic is null; its default "build-with-buildbot" one-shot-imports
#     every repository carrying that topic on an empty DB.
#   - nginx.enable stays true, so the service listens only on
#     /run/nixbot/web.sock and binds no TCP port.
#   - A dedicated GitHub App: nixbot needs Checks write and the
#     check_run/check_suite events. It also needs Pull requests: Read and
#     write, because the browser-evidence effect comments through
#     /api/v1/pr-comment and GitHub answers 403 to that comment with
#     read-only access (nixbot docs/GITHUB.md).
#
# The webhook secret has two sources and they must agree. The application was
# registered through GitHub's App manifest flow, which generated a webhook
# secret of its own; the nixbot-github-webhook-secret generator below
# independently generates a different one. This generator is authoritative, so
# the application's webhook secret must be replaced with its value at
# deployment, or every delivery fails signature validation.
{
  config,
  inputs,
  ...
}:
let
  flakeLib = config.flake.lib;
  flakeModules = config.flake.modules.nixos;
in
{
  # The patches nixbot is built with, in application order. Shared with
  # checks.x86_64-linux.nixbot-eval-record, which runs the patched runner,
  # and checks.x86_64-linux.nixbot-upload-local.
  #
  # A merge-queue batch reusing its PR build would otherwise never get
  # nixbot/effects, stalling gitea-mq until its check timeout.
  # A renamed or removed effect's last failed run would otherwise stay in
  # the web "N failing" count, since it never runs again to clear it.
  # Nothing would record an evaluation's memory peak against its ceiling,
  # its kills, or which evaluator ran: the evaluation-record patch logs one
  # `evaluation finished` JSON line per evaluation, which the dev-loop
  # collection copies into devloop.eval_run (modules/nixos/devloop-collection.nix).
  # It is written against upstream's names so it can be offered to
  # Mic92/nixbot. nixbot skips an attribute whose outputs are already in
  # the store (skipped_local), assuming, since buildbot-nix, that CI built
  # and uploaded them earlier or they came from the cache; magnetite also
  # builds outside nixbot (remote builds for stibnite and pyrite, agents'
  # builds), so those outputs never reached the cache (F81, 383
  # x86_64-linux check outputs in the week to 2026-11-19). The
  # upload-local-outputs patch relaxes that assumption in every build: it
  # queues the skipped outputs too, in one batch per build. Pull request
  # builds included, since a fast-forward landing reuses the pull request's
  # build for the default branch and runs nothing. cache-completeness.service
  # (modules/nixos/cache-completeness.nix) watches for misses at run time.
  #
  # A push that shares another branch's build would otherwise be delivered to
  # onEvent under that branch, and `when.branches` would not match the branch
  # that was pushed: the pushed-branch patch
  # delivers the branch that was pushed. For every onEvent effect, a merge
  # that lands with a batch, whose build it shares, now finishes as `main`
  # rather than under the batch branch's name.
  #
  # A commit pushed while another commit with its tree is still building, as
  # gitea-mq does when it bisects a batch, would otherwise never get
  # nixbot/effects, which the merge queue requires, and on main its effects
  # would not run: the shared-build-effects patch gives each such commit the
  # effects step under its own branch. It rewrites lines that the
  # gated-reuse-effects-summary patch adds, so it applies after that one.
  # Neither gave such a commit's onEvent effects their run: a pull request
  # sharing a build got no build_finished, so a required status set by one
  # never came and the queue waited for ever. The shared-build-events patch
  # delivers the events to each sharing head once, after the two before it.
  #
  # A pushed tag runs the tagged commit's own effects, and the commit need
  # not be on main. nixbot asks a secret's `condition` only for an effect
  # that declares a secretsMap, so an effect without one could read a secret
  # limited to the default branch: the secret-conditions patch asks it for
  # every effect. Its log line then also names a pushed tag, which
  # tag-push-probe reads.
  #
  # nixbot has no setting for which repositories may run effects, and an effect
  # has the host's network and the forge token even without a secrets file. The
  # effects-need-secrets patch refuses each effect of a repository without one,
  # where the unit sets NIXBOT_EFFECTS_NEED_SECRETS (below).
  # checks.x86_64-linux.nixbot-effects-refused runs it. It can go once nixbot
  # has a setting of its own for this.
  #
  # nixbot asks a pull request's flake for its effects at the request's own
  # head, in a clone that lacks older files, and nix cannot fetch them. Behind
  # main the question would fail where main has changed a file since, and the
  # red nixbot/effects would stay on main after the merge. The failed-discovery
  # patch fetches the head's files, and posts main's own later answer when that
  # is "no effects".
  #
  # nixbot marks a build's effects as started, then asks the flake for them,
  # and only then writes them down. A restart of the host in between would lose
  # the effects of a merge without a word. The effects-claim patch writes the
  # mark and the effects in one transaction, so that the build taken up again
  # asks once more. It applies after the failed-discovery patch, whose lines it
  # builds on. vmTests.x86_64-linux.nixbot-restart restarts nixbot at that
  # moment.
  #
  # After a move of nixbot's pin, run nixbot's own tests with these patches,
  # which no check does: nix build --impure --expr 'let f = builtins.getFlake (toString ./.); in (builtins.getFlake "github:Mic92/nixbot/${f.inputs.nixbot.rev}").checks.${builtins.currentSystem}.nixbot-tests.overridePythonAttrs { patches = f.lib.nixbotPatches; }'
  #
  # Not patched: _dispatch_build (orchestrator.py) checks ancestry, awaits,
  # then registers, so gitea-mq's back-to-back pushes of one batch ref can
  # cancel the newest build as "superseded"; gitea-mq then bisects and the
  # batch reports flaky=true. Fails safe; seen once in 27 multi-PR batches
  # (2026-09-20..10-14), against a hot upstream file to carry a patch on.
  flake.lib.nixbotPatches = [
    ./nixbot-gated-reuse-effects-summary.patch
    ./nixbot-failing-effects-defined.patch
    ./nixbot-evaluation-record.patch
    ./nixbot-upload-local-outputs.patch
    ./nixbot-pushed-branch.patch
    ./nixbot-shared-build-effects.patch
    ./nixbot-shared-build-events.patch
    ./nixbot-secret-conditions.patch
    ./nixbot-effects-need-secrets.patch
    ./nixbot-failed-discovery.patch
    ./nixbot-effects-claim.patch
  ];

  # The patches nixbot's niks3 uploader is built with. Shared with
  # checks.x86_64-linux.niks3-realisation-lookup. Before uploading, a
  # push asks `nix realisation info` for each content-addressed path's
  # deriver output and bisects on failure. A query for a derivation the
  # store does not hold, such as a substituted path's deriver, cannot
  # succeed, so the patch asks the store once which it holds and skips the
  # rest. Without `nix-store` on the uploader's PATH it queries them all.
  flake.lib.niks3ClientPatches = [ ./niks3-realisation-lookup.patch ];

  # The projects held enabled or disabled at every start of nixbot, over the
  # web page's switch. nixbot builds a repository and runs its effects while
  # its row in `projects` is enabled. Taking its name off repoAllowlist does
  # not stop that: it only ends the row's updates (nixbot/repos.py), and events
  # are matched by GitHub's repository id, which a rename and a transfer keep,
  # so the rows are named by it. All repositories below are written from
  # sciexp/orbifold, whose builds cover what comes from there. ironstar and
  # vanixiets are built at their own addresses too, since robots open requests
  # there. vanixiets' checks are the same derivations as in sciexp/orbifold, so
  # each publication costs an evaluation and no build. kinestar and totum are private copies, built to show
  # that each stands without sciexp/orbifold. No effect of any runs, for none
  # has a secrets file (NIXBOT_EFFECTS_NEED_SECRETS below).
  # A row is made only when nixbot first finds a repository, after this
  # statement has run, so a new entry takes hold at the start after that.
  flake.lib.nixbotProjects = [
    {
      id = "807284872";
      names = [
        "cameronraysmith/vanixiets"
        "sciexp/vanixiets"
      ];
      enabled = true;
    }
    {
      id = "1118588280";
      names = [ "sciexp/ironstar" ];
      enabled = true;
    }
    {
      id = "1517474063";
      names = [ "sciexp/kinestar" ];
      enabled = true;
    }
    {
      id = "1517553883";
      names = [ "sciexp/totum" ];
      enabled = true;
    }
  ];

  # A new database has no `projects` before nixbot's first start.
  flake.lib.nixbotProjectsSql = lib: projects: ''
    SELECT to_regclass('projects') IS NOT NULL AS migrated \gset
    \if :migrated
    UPDATE projects SET enabled = held.enabled, updated_at = now()
    FROM (VALUES ${
      lib.concatMapStringsSep ", " (p: "('${p.id}', ${lib.boolToString p.enabled})") projects
    }) AS held (id, enabled)
    WHERE forge = 'github' AND forge_repo_id = held.id
      AND projects.enabled <> held.enabled;
    \endif
  '';

  # Of the names in effects.perRepoSecretFiles, those that are not one
  # repository's. nixbot also takes `<forge>:<owner>/*`, and then hands the
  # owner's secrets to every repository of theirs that is switched on
  # (nixbot/effects.py, resolve_effects_secret).
  flake.lib.nixbotSharedSecretHolders = builtins.filter (
    holder: builtins.match "[^:/*]+:[^/*]+/[^/*]+" holder == null
  );

  # Where nixbot's account finds keys and tokens outside its state directory:
  # the secrets files, and its runtime directory with the forge token. A unit
  # that runs as nixbot without needing one lists them in InaccessiblePaths.
  # systemd itself hides the credentials of nixbot.service from such a unit.
  flake.lib.nixbotSecretPaths = [
    "-/run/secrets"
    "-/run/secrets.d"
    "-/run/nixbot"
  ];

  flake.modules.nixos.nixbot =
    {
      config,
      lib,
      options,
      pkgs,
      ...
    }:
    {
      # The host nixbot evaluates on also measures what competes with those
      # evaluations for its memory (CAM-111 design D11), which is why the
      # budget comes with this module rather than with the host.
      #
      # The iets evaluator (CAM-111 design D3) is built from this host's own
      # stock evaluator, whose patched `nix` it carries, and is what nixbot
      # evaluates with (services.nixbot.packages.nix-eval-jobs below).
      imports = [
        flakeModules.magnetite-memory-budget
        (
          {
            lib,
            options,
            pkgs,
            ...
          }:
          {
            options.vanixiets.nixbot.ietsEvaluator = lib.mkOption {
              type = lib.types.package;
              readOnly = true;
              default =
                flakeLib.mkNixEvalJobsIets pkgs inputs.iets.packages.${pkgs.stdenv.hostPlatform.system}.default
                  options.services.nixbot.packages.nix-eval-jobs.default;
              defaultText = lib.literalExpression "flake.lib.mkNixEvalJobsIets pkgs inputs.iets.packages.\${system}.default options.services.nixbot.packages.nix-eval-jobs.default";
              description = "iets as a nix-eval-jobs package for nixbot, built from this host's stock evaluator.";
            };
          }
        )
      ];

      # GitHub App private key (populated manually via clan vars set)
      vanixiets.secrets.nixbot-github-app-secret-key = {
        files."key.pem" = {
          owner = "nixbot";
          restartUnits = [ "nixbot.service" ];
        };
        script = ''
          echo "nixbot GitHub App private key: populate via clan vars set" >&2
          exit 1
        '';
      };

      # GitHub OAuth secret (populated manually via clan vars set)
      vanixiets.secrets.nixbot-github-oauth-secret = {
        files."secret" = {
          owner = "nixbot";
          restartUnits = [ "nixbot.service" ];
        };
        script = ''
          echo "nixbot GitHub OAuth secret: populate via clan vars set" >&2
          exit 1
        '';
      };

      vanixiets.secrets.nixbot-github-webhook-secret = {
        files."secret" = {
          owner = "nixbot";
          restartUnits = [ "nixbot.service" ];
        };
        runtimeInputs = [ pkgs.openssl ];
        script = ''
          openssl rand -hex 32 > $out/secret
        '';
      };

      services.nixbot = {
        enable = true;
        domain = "nixbot.scientistexperience.net";

        admins = [ "github:cameronraysmith" ];

        # Mac checks are required like every other check. They were
        # best-effort (ignoreFailure) until 2026-11-25, which let a real Mac
        # regression go green (build 2456) and left seven updates unproven
        # on 2026-11-24 (builds 3001-3008). The cost: with no Mac builder
        # reachable, nothing lands. In an emergency, `attribute =
        # "checks.x86_64-linux"` in nixbot.toml restricts nixbot to Linux
        # checks without a deploy. The alternative, telling an absent Mac
        # from a failed check, is analysed in commit 7b4f12bb. Both lists are
        # flake.lib.gatedSystems, the only systems the flake publishes
        # checks for; nixbot.toml's attribute "checks" is narrowed to
        # evalSystems (nixbot/nixbot/nix/select.nix:37-50).
        buildSystems = flakeLib.gatedSystems;
        evalSystems = flakeLib.gatedSystems;

        # Caps concurrent `nix build` client processes, not CPU: the default
        # (the 16 cores) let darwin attributes, which wait on a remote Mac,
        # hold every slot while stibnite slept, so no x86_64-linux attribute
        # started for 2.5 h (builds 1381-1388). Nothing host-wide bounds local
        # builds: the daemon's max-jobs counts per client connection, so each
        # of these clients may run max-jobs builds, and the auto-allocated uid
        # pool is nix's default of 128 ranges, no fewer than the clients. Each
        # remote builder is bounded by its nix.buildMachines maxJobs.
        buildConcurrency = 128;

        # Below gitea-mq's one-hour batch check timeout, so a stuck attribute fails as itself first; above the longest successful attribute (49 min).
        buildTimeout = 55 * 60;
        # An optimised Rust build can print nothing for longer than the default of 20 minutes; the limit above holds in any case.
        buildMaxSilentTime = 55 * 60;

        # The builds of a round start while its evaluation still runs, and the
        # two share the host's memory: the evaluation keeps workers x
        # max-memory-size, plus the attribute in flight, until it ends. More
        # workers push the builds of a large round into swap.
        # nix-eval-jobs-host.nix states the same bound, and a check holds the
        # two equal.
        evalWorkerCount = 3;
        evalMaxMemorySize = 3072;

        github = {
          enable = true;

          # Public identifiers of the dedicated application github.com/apps/sciexp-nixbot.
          appId = 4743700;
          oauthId = "Iv23lie8GaDpY0cPXGg4"; # gitleaks:allow

          appSecretKeyFile = config.vanixiets.secrets.nixbot-github-app-secret-key.files."key.pem".path;
          webhookSecretFile = config.vanixiets.secrets.nixbot-github-webhook-secret.files."secret".path;
          oauthSecretFile = config.vanixiets.secrets.nixbot-github-oauth-secret.files."secret".path;

          # Default is "build-with-buildbot", which one-shot-imports every
          # repository carrying that topic against an empty DB.
          topic = null;

          # nixbot serves only the repositories named here. Entries are
          # forge-local names, without the "github:" prefix that
          # perRepoSecretFiles keys carry.
          # Everything built for a repository on this list, a private one
          # included, is uploaded to a cache that anyone can read; nixbot
          # hides only a private repository's pages and logs.
          # Every name in flake.lib.nixbotProjects stays here, a repository
          # that is never built included: discovery deletes a disabled row it
          # no longer finds, and its builds and logs with it.
          repoAllowlist = [
            "cameronraysmith/vanixiets"
            "sciexp/ironstar"
            "sciexp/kinestar"
            "sciexp/orbifold"
            "sciexp/totum"
            "sciexp/vanixiets"
          ];
        };

        # Hold pull requests from outside the repositories until a maintainer
        # approves CI for them. Upstream's default also trusts CONTRIBUTOR,
        # which is anyone with a previously merged pull request; dropping it
        # gates them too. Pull requests whose head branch lives in the base
        # repository, renovate's and the flake updater's included, are always
        # trusted, since pushing that branch already needed write access
        # (nixbot/nixbot/approval.py:31-38).
        #
        # Never approve a stranger's: the approval is kept for the pull request
        # and not for the commit that was read (nixbot/queries/approvals.sql,
        # PrApproved), so whatever its author pushes afterwards is built without
        # a question. A person reads the commit and brings it into
        # sciexp/orbifold, where the checks run on what was read.
        #
        # A project can switch the question off in its nixbot.toml. That is read
        # from the default branch, so no pull request can (default_branch_repo_config
        # in nixbot/nixbot/orchestrator.py). Members and collaborators of the
        # owner's organization are built without a question.
        prApproval = {
          enable = true;
          trustedAssociations = [
            "OWNER"
            "MEMBER"
            "COLLABORATOR"
          ];
        };

        # The module creates the vhost proxying to /run/nixbot/web.sock and this
        # flag makes it forceSSL + enableACME.
        nginx.enableACME = true;

        database.createLocally = true;

        # Push successful builds to the fleet's binary cache. Without it the
        # service builds correctly and uploads nothing: the uploader set
        # defaults to the empty list, so no upload is attempted and no signal
        # is emitted anywhere. The public URL
        # rather than a local socket keeps the endpoint reachable from future
        # remote builders.
        #
        # This option surface is ours; the mechanism behind it is not. Upstream
        # implements these four settings by registering an entry in
        # services.nixbot.uploaders (nixosModules/niks3.nix), a whole-closure
        # push queue that replaced the per-attribute post-build step it used to
        # emit. Uploader failures are logged and never fail a build, which is
        # the same bargain the incumbent's warnOnly post-build step takes.
        niks3 = {
          enable = true;
          serverUrl = "https://niks3.scientistexperience.net";
          authTokenFile = config.vanixiets.secrets.niks3-api-token.files."token".path;
          package = inputs.niks3.packages.${config.nixpkgs.hostPlatform.system}.niks3.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ flakeLib.niks3ClientPatches;
          });
        };
      };

      services.nginx.virtualHosts.${config.services.nixbot.domain}.locations =
        let
          vhost = config.services.nginx.virtualHosts.${config.services.nixbot.domain};
        in
        # Prometheus endpoint: loopback and mesh only
        flakeLib.nginxMetricsLocation vhost
        // {
          # AI crawlers read the build logs in bulk. Those that honour
          # robots.txt stop by it. `*` keeps search engines out too, since
          # nobody needs build logs in search results; the group before it
          # keeps link previews, whose fetchers may honour the file.
          "= /robots.txt".alias = pkgs.writeText "robots.txt" ''
            User-agent: facebookexternalhit
            User-agent: LinkedInBot
            User-agent: Twitterbot
            Disallow:

            User-agent: *
            Disallow: /api/
            Disallow: /builds
            Disallow: /projects/
            Disallow: /repos/
          '';

          # The build and log pages, refused to the training crawlers seen
          # reading them, by the name each operator documents. Webhooks and
          # the API stay under `/`, which refuses no agent. A function, because
          # copying `/` in a plain attribute set recurses infinitely.
          "/repos/" =
            _:
            vhost.locations."/"
            // {
              extraConfig = vhost.locations."/".extraConfig + ''
                if ($http_user_agent ~ "(ClaudeBot|GPTBot|Reflectionbot|meta-externalagent)/") {
                  return 403;
                }
              '';
            };
        };

      # Loopback-only scrape endpoint for magnetite's collector (design D9).
      # nixbot binds no TCP port, and a scrape through the public vhost's
      # /metrics would not arrive from loopback.
      services.nginx.virtualHosts."nixbot-metrics-loopback" = {
        listen = [
          {
            addr = "127.0.0.1";
            port = 9180;
          }
        ];
        locations."/metrics".proxyPass = "http://unix:/run/nixbot/web.sock";
      };

      # The service-wide backstop on the evaluation, set far above what the
      # workers can hold so that the evaluator's own budget (the flags above)
      # binds first. Throttling evaluator heaps at
      # this limit is what crawled with two systems, so it must not bind in
      # normal operation.
      # MemoryMax is deliberately absent: nixbot runs each eval in a delegated
      # cgroup leaf, and when a parent limit binds, the kernel declares OOM at
      # the service and picks the largest process in the whole subtree, the
      # nixbot daemon included (measured in a replica,
      # logs/nixbot-memorymax-oom-victim.md).
      # No ManagedOOM* knob either: systemd-oomd kills a descendant cgroup of
      # the unit, and the daemon's own `main` sits beside the eval leaves, so the
      # same victim risk applies and was not measured away.
      systemd.services.nixbot.serviceConfig.MemoryHigh = "20G";

      # The evaluator runs in this unit and the builds in nix-daemon.service
      # beside it, both under system.slice with the default weight of 100.
      # The daemon's worker processes for the evaluator also run in
      # nix-daemon.service; nix-build-groups gives them a higher CPU weight than
      # the builds.
      # Few evaluator processes stand against many build threads, and every
      # build of a round waits for the evaluation, so it goes first.
      systemd.services.nixbot.serviceConfig.CPUWeight = 400;

      # nixbot forwards NIX_* into its evaluator sandbox and has no option for
      # extra evaluation arguments, so the setting is scoped to its unit.
      systemd.services.nixbot.environment.NIX_CONFIG = "allow-import-from-derivation = false";

      # Only a repository with a secrets file runs effects here
      # (nixbot-effects-need-secrets.patch). The projects have none, held by an
      # assertion below: what is merged at their own addresses is only built.
      systemd.services.nixbot.environment.NIXBOT_EFFECTS_NEED_SECRETS = "1";

      # Names the evaluator in each `evaluation finished` record
      # (nixbot-evaluation-record.patch) as "<evaluator> <version>": a wrapped
      # evaluator's `unwrapped.evaluator`, or nix-eval-jobs for nixbot's own.
      systemd.services.nixbot.environment.NIXBOT_EVALUATOR =
        let
          evaluator = config.services.nixbot.packages.nix-eval-jobs;
        in
        "${evaluator.unwrapped.evaluator or "nix-eval-jobs"} ${evaluator.version}";

      # Every evaluation queues on the host evaluation lock and runs at
      # oom_score_adj 900 (modules/nixos/nix-eval-lock.nix). The evaluator is
      # iets (CAM-111): the wrapper sits over the iets package, which keeps
      # the name nix-eval-jobs and forwards the stock build's `nix` passthru,
      # so the patched nix CLI on the service PATH and the nixbot package
      # itself are unchanged. nixbot runs the bare name from the service PATH
      # inside its bwrap sandbox, which is why the lock lives under /etc/nix.
      # Going back to the stock evaluator replaces
      # config.vanixiets.nixbot.ietsEvaluator on the one line below with
      # pkgs.nix-eval-jobs, the build that is nix-eval-jobs-stock on this host.
      # The nixbot module's own default is linked against an older Nix, for
      # which nix-eval-jobs does not compile. The stock build brings its own
      # Nix, unpatched, to the service PATH.
      services.nixbot.packages.nix-eval-jobs = lib.mkIf config.services.nixEvalLock.enable (
        config.services.nixEvalLock.wrap config.vanixiets.nixbot.ietsEvaluator
      );

      # flake.lib.nixbotProjects; checks.x86_64-linux.nixbot-projects runs it.
      systemd.services.nixbot.serviceConfig.ExecStartPre =
        "${lib.getExe' config.services.postgresql.package "psql"} -X -q -v ON_ERROR_STOP=1 -h /run/postgresql -d nixbot -f ${pkgs.writeText "nixbot-projects.sql" (flakeLib.nixbotProjectsSql lib flakeLib.nixbotProjects)}";

      assertions = [
        {
          assertion = lib.all (name: lib.elem name config.services.nixbot.github.repoAllowlist) (
            lib.concatMap (project: project.names) flakeLib.nixbotProjects
          );
          message = "nixbot: every name in flake.lib.nixbotProjects must stay on repoAllowlist, or nixbot deletes a disabled project with its builds and logs.";
        }
        {
          assertion =
            flakeLib.nixbotSharedSecretHolders (lib.attrNames config.services.nixbot.effects.perRepoSecretFiles)
            == [ ];
          message = "nixbot: effects.perRepoSecretFiles must name one repository each, <forge>:<owner>/<name>; for a whole owner, every repository that somebody switches on would get the secrets.";
        }
        {
          # An entry for a whole owner would escape this comparison; the
          # assertion above already refuses each such entry.
          assertion =
            lib.intersectLists (map (name: "github:${name}") (
              lib.concatMap (project: project.names) flakeLib.nixbotProjects
            )) (lib.attrNames config.services.nixbot.effects.perRepoSecretFiles) == [ ];
          message = "nixbot: no repository in flake.lib.nixbotProjects may have a secrets file: with one, its effects would run.";
        }
      ];

      services.nixbot.packages.nixbot =
        options.services.nixbot.packages.nixbot.default.overridePythonAttrs
          (old: {
            patches = (old.patches or [ ]) ++ flakeLib.nixbotPatches;
          });
    };

  flake.secretRotation.secrets = {
    "vars:nixbot-github-app-secret-key" = {
      origin = "issued";
      place = "github-cameron";
      procedure = "reissue-set";
      class = "app-key";
      overlap = true;
    };
    "vars:nixbot-github-oauth-secret" = {
      origin = "issued";
      place = "github-cameron";
      procedure = "reissue-set";
      class = "app-key";
    };
    "vars:nixbot-github-webhook-secret" = {
      origin = "generated";
      place = "github-cameron";
      procedure = "regenerate-and-mirror";
      class = "webhook";
    };
  };
}
