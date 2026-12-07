{
  # OUTER: Flake-parts module signature
  config,
  ...
}:
let
  inherit (config.flake.lib) vars;
  content =
    {
      # INNER: Home-manager module signature
      config,
      pkgs,
      lib,
      flake, # the home's own module argument (flake.lib.homeFlake)
      ...
    }:
    let
      # Alias set from the dev-graph cookbook's omnigraph-config.example.yaml,
      # retargeted from its `local-reader` target to our magnetite deployment.
      # Aliases carry no parameter list; pass a query's parameters by name,
      # e.g. `omnigraph alias issue --params '{"slug":"iss-…"}'`.
      devGraphAlias = query: {
        target = "magnetite";
        graph = "cookbook-dev-graph";
        inherit query;
      };
      # The person's own token for magnetite's omnigraph server, delivered to
      # this home by the omnigraph-access clan service's client role
      # (flake.lib.omnigraphAccess) on the hosts that role lists; null
      # elsewhere and in a standalone home.
      omnigraphTokenFile =
        config.vanixiets.secrets.${flake.lib.omnigraphTokenGenerator config.home.username}.files.token.path
        or null;
    in
    {
      home.packages = [
        flake.inputs.niks3.packages.${pkgs.stdenv.hostPlatform.system}.niks3
      ]
      ++ [
        # On PATH for per-repository opt-in ergonomics: gpg.x509.program is
        # written by hand in a repo-local config, and the alternative is
        # pasting a store path that goes stale on the next update. Nothing
        # invokes it until someone opts in. The credential helper needs no
        # such entry — generated config references it by absolute store path.
        pkgs.buzz-git-sign-nostr
      ]
      # Apple's ssh stays `ssh` on a Mac (modules/home/security/tools.nix); the
      # steering key goes through ssh-sk. Elsewhere nixpkgs OpenSSH is `ssh`.
      ++ lib.optional pkgs.stdenv.hostPlatform.isDarwin pkgs.ssh-sk;

      aiSkills.extraSkills = flake.lib.linearSkills pkgs;

      # User-level OpenSpec install (skills, schema bundle, and the global
      # config.json) is provided by the opt-in programs.openspec module in
      # modules/home/ai/openspec/default.nix.
      programs.openspec.enable = true;

      programs.omp.settings = {
        tui.vimMode = true;
        tui.vimModeDisplay = "icon";
        composer.shape = "pi";
      };

      programs.omnigraph = {
        enable = true;
        # The desktop client is set per host attachment (studio.enable in
        # modules/lib/host-users.nix: stibnite and pyrite); elsewhere this home
        # reaches the servers and standalone configurations without it.
        settings = {
          version = 1;

          # magnetite's omnigraph-server behind cinnabar's Caddy, reached by
          # its tincr mesh name because Nix-built clients on the Macs cannot
          # reach ZeroTier names. The Caddy internal CA is appended here so
          # the CLI trusts it on hosts that carry no OS trust entry for it.
          # The token is the person's own actor's, read from its delivered
          # file where the host has one, and otherwise from the OS secure
          # store: `omnigraph credentials set --target magnetite --stdin`.
          targets.magnetite = {
            kind = "server";
            endpoint = "https://omnigraph.${flake.lib.fleet.domain}";
            default_graph = "cookbook-dev-graph";
            auth = {
              provider = "token";
              source = if omnigraphTokenFile == null then { store = { }; } else { file = omnigraphTokenFile; };
            };
            transport.tls.ca = {
              mode = "append";
              file = "${
                vars.path {
                  machine = "cinnabar";
                  generator = "caddy-root-ca";
                  file = "root.crt";
                }
                + "/value"
              }";
            };
          };

          defaults.target = "magnetite";

          aliases = {
            issue = devGraphAlias "issue_lookup";
            epic = devGraphAlias "epic_lookup";
            pr = devGraphAlias "pr_lookup";

            ready = devGraphAlias "ready";
            blocked = devGraphAlias "blocked";
            blocked-parent = devGraphAlias "blocked_by_parent";
            blocked-epic = devGraphAlias "blocked_by_epic";
            blocked-gate = devGraphAlias "blocked_by_gate";
            blocked-wait = devGraphAlias "blocked_by_wait";
            blocked-upstream = devGraphAlias "blocked_on_upstream";
            stale = devGraphAlias "stale_candidates";

            epic-issues = devGraphAlias "epic_issues";
            epic-open = devGraphAlias "epic_open_issues";

            release-prs = devGraphAlias "release_prs";
            issue-prs = devGraphAlias "issue_implementations";
            prs-comp = devGraphAlias "prs_for_component";
            issues-comp = devGraphAlias "issues_for_component";

            incident-cause = devGraphAlias "incident_root_cause";
            incident-blast = devGraphAlias "incident_components";
            learnings-incident = devGraphAlias "learnings_for_incident";

            unheld-invariants = devGraphAlias "unheld_invariants";
            gaps = devGraphAlias "gaps_undermining_invariants";
            assumptions = devGraphAlias "assumptions";
            caps-tier = devGraphAlias "capabilities_by_tier";
            decisions-comp = devGraphAlias "decisions_for_component";
            no-spec = devGraphAlias "components_without_spec";
            no-cap-impl = devGraphAlias "capabilities_without_component";

            open-epics = devGraphAlias "open_epics";
            epic-counts = devGraphAlias "epic_issue_counts";
            issue-detail = devGraphAlias "issue_detail";
            issue-blockers = devGraphAlias "issue_blockers";
            issue-parents = devGraphAlias "issue_parents";
            issue-epic-parent = devGraphAlias "issue_parent_epic";
            issue-gates = devGraphAlias "issue_gates";
            issue-waits-on = devGraphAlias "issue_waits_on";
            issue-comments = devGraphAlias "issue_comments";

            sem-issue = devGraphAlias "search_issues";
            sem-epic = devGraphAlias "search_epics";
            sem-spec = devGraphAlias "search_specs";
            sem-decision = devGraphAlias "search_decisions";
            sem-learning = devGraphAlias "search_learnings";
            sem-invariant = devGraphAlias "search_invariants";
            sem-principle = devGraphAlias "search_principles";
            sem-gap = devGraphAlias "search_gaps";
            sem-cap = devGraphAlias "search_capabilities";
            sem-pr = devGraphAlias "search_prs";
            sem-incident = devGraphAlias "search_incidents";
          };
        };
      };

      # sops-nix configuration for crs58/cameron user
      # 22 secrets: development-radicle + development-vcs-personal + ai + shell aggregates
      sops = {
        secrets = {
          github-token = { };
          ssh-signing-key = {
            mode = "0400";
          };
          glm-api-key = { };
          tm-source-drive-data-root = { };
          firecrawl-api-key = { };
          huggingface-token = { };
          cerebras-api-key = { };
          linear-api-key-personal = { };
          linear-api-key-work = { };
          linear-workspace-personal = { };
          linear-workspace-work = { };
          context7-api-key = { };
          # Hindsight cloud token for the standalone hindsight CLI, rendered to
          # ~/.hindsight/config by the template below. omp no longer reads it:
          # its memory backend is mnemopi, which is local and unauthenticated.
          hindsight-api-token = { };
          # Moshi pairing token, copied from the app's Settings -> Hooks screen
          # and consumed once per host by the moshi-hook launcher in
          # modules/home/ai/moshi. Seeded blank in secrets.yaml because
          # sops-nix validates every declared key when the generation is built:
          # the key has to exist before the token does. A blank value leaves
          # the daemon serving its local socket unpaired.
          moshi-pairing-token = {
            mode = "0400";
          };
          bitwarden-email = { };
          atuin-key = { };
          mcp-agent-mail-bearer-token = { };
          buzz-nsec = { };
          git-credentials = {
            mode = "0400"; # Read-only: prevent git credential-store from modifying
            path = "${config.home.homeDirectory}/.git-credentials";
          };
          aws-credentials = {
            mode = "0600"; # AWS SDK requires 600 for credentials file
            path = "${config.home.homeDirectory}/.aws/credentials";
          };
          niks3-auth-token = {
            path = "${config.xdg.configHome}/niks3/auth-token";
          };
          nsc-token = {
            mode = "0400";
          };
        };

        templates."linear-credentials.toml" = flake.lib.mkLinearCredentialsTemplate config;

        # hindsight CLI credentials, rendered immutably from sops so the CLI
        # works without a `hindsight configure` step.
        #
        # This is now the only consumer of hindsight-api-token: omp's memory
        # backend moved to the local mnemopi store, and with it went the
        # ~/.omp/.env template that carried the same secret under omp's own
        # spelling. The CLI reads HINDSIGHT_API_KEY and HINDSIGHT_API_URL
        # (src/config.rs), never HINDSIGHT_API_TOKEN. Its resolution order is
        # environment, then named profile, then this file, then a localhost
        # default, so writing it here leaves the environment free to override
        # per invocation.
        #
        # Read-only (0400): change the URL with --api-url or the environment,
        # never via `hindsight configure`, which would clobber this file.
        templates."hindsight-cli-config" = {
          mode = "0400";
          path = "${config.home.homeDirectory}/.hindsight/config";
          content = ''
            api_url = "https://api.hindsight.vectorize.io"
            api_key = "${config.sops.placeholder."hindsight-api-token"}"
          '';
        };

        templates."nsc-token.json" = {
          mode = "0400";
          content = builtins.toJSON {
            bearer_token = config.sops.placeholder."nsc-token";
          };
        };

        # Note: Radicle keys deployed via home.file below (not sops.templates due to pure eval path issues)
      };

      # The token is a bearer credential for registering this host with Moshi,
      # so the daemon is handed the decrypted path rather than the value; see
      # modules/home/ai/moshi for how the launcher consumes it.
      services.moshi-hook.pairingTokenFile = config.sops.secrets.moshi-pairing-token.path;

      # huggingface_hub reads the token from this file when HF_TOKEN is unset,
      # so the value never enters the environment.
      home.sessionVariables.HF_TOKEN_PATH = config.sops.secrets.huggingface-token.path;

      # nsc authenticates with this read-only token file whenever
      # NSC_TOKEN_FILE is set; an interactive login kept under
      # `nsc --keychain <name>` is unaffected because --keychain bypasses
      # the variable.
      home.sessionVariables.NSC_TOKEN_FILE = config.sops.templates."nsc-token.json".path;

      # Deploy radicle public key (not secret - can be plaintext, but identity-bound)
      # This is the SSH public key used for Radicle node identity
      home.file.".radicle/keys/radicle.pub".text = ''
        ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdO9rInDa9HvdtZZxmkgeEdAlTupCy3BgA/sqSGyUH+ ${flake.users.crs58.meta.email}
      '';

      # Note: Radicle signing key linked via activation script in radicle.nix
      # Cannot use home.file.source with sops.secrets.path due to pure eval mode restrictions
      # TODO: Investigate sops-nix symlink option or activation script approach

      programs.git.settings = {
        # buzz-nsec keeps the default sops path while git-credentials and
        # aws-credentials at :77-84 set explicit ones. That asymmetry is two
        # different requirements, not an inconsistency: those two consumers need
        # a fixed location, whereas an explicit `path` materializes a per-secret
        # symlink and git-sign-nostr's open_keyfile
        # (crates/git-sign-nostr/src/lib.rs) opens with O_NOFOLLOW. The default
        # materializes a regular file inside a symlinked generation directory,
        # and O_NOFOLLOW constrains only the trailing component, so it is
        # accepted. Nothing invokes git-sign-nostr today, so this constrains no
        # active path; it applies the moment anyone opts in per-repository.
        nostr.keyfile = config.sops.secrets.buzz-nsec.path;

        # `*` matches exactly one label, so this covers every community on
        # communities.buzz.xyz. The leading "" clears the inherited generic
        # helper chain from development/git.nix, whose `store --file` helper is
        # fatal against the read-only sops-rendered ~/.git-credentials.
        credential."https://*.communities.buzz.xyz/git" = {
          helper = [
            ""
            (lib.getExe' pkgs.buzz-git-credential-nostr "git-credential-nostr")
          ];
          useHttpPath = true;
        };
      };
    };
in
{
  flake.users.crs58.contentPrivate = config.flake.lib.mkUserContent "crs58" content;

  flake.secretRotation.secrets =
    let
      file = "legacy:secrets/home-manager/users/crs58/secrets.yaml";
      issued = place: class: {
        origin = "issued";
        inherit place class;
        procedure = "reissue-legacy";
      };
      identifier = place: {
        origin = "issued";
        inherit place;
        class = "identifier";
      };
    in
    {
      "${file}#niks3-auth-token" = {
        origin = "generated";
        place = "clan";
        procedure = "reissue-legacy";
        class = "service-shared";
        risk = "outside";
        mirrors = [ "vars:niks3-api-token" ];
      };
      "${file}#hindsight-api-token" = issued "hindsight" "third-party-key";
      "${file}#linear-workspace-personal" = identifier "linear";
      "${file}#linear-api-key-personal" = issued "linear" "third-party-key" // {
        overlap = true;
      };
      "${file}#linear-workspace-work" = identifier "linear";
      "${file}#linear-api-key-work" = issued "linear" "third-party-key" // {
        overlap = true;
      };
      "${file}#honcho-api-key" = issued "honcho" "third-party-key";
      "${file}#github-token" = issued "github-cameron" "forge-token";
      "${file}#buzz-nsec" = {
        origin = "generated";
        place = "nostr";
        procedure = "reissue-legacy";
        class = "signing-key";
      };
      "${file}#rclone-gdrive-client-secret" = issued "google-oauth" "app-key";
      "${file}#rclone-gdrive-token" = issued "google-oauth" "forge-token";
      "${file}#ssh-signing-key" = {
        origin = "imported";
        place = "keystore";
        procedure = "reissue-legacy";
        class = "signing-key";
      };
      "${file}#ssh-public-key" = {
        origin = "imported";
        place = "keystore";
        class = "identifier";
      };
      "${file}#glm-api-key" = issued "zai" "third-party-key";
      "${file}#cerebras-api-key" = issued "cerebras" "third-party-key";
      "${file}#firecrawl-api-key" = issued "firecrawl" "third-party-key";
      "${file}#huggingface-token" = issued "huggingface" "third-party-key";
      "${file}#bitwarden-email" = identifier "keystore";
      "${file}#atuin-key" = {
        origin = "generated";
        place = "atuin";
        procedure = "event-only";
        class = "data-key";
      };
      # Whether a holder outside the fleet can use this token has not been
      # established either way, so its risk takes the higher reading.
      "${file}#mcp-agent-mail-bearer-token" = {
        origin = "generated";
        place = "mcp-agent-mail";
        procedure = "reissue-legacy";
        class = "service-shared";
        risk = "outside";
      };
      "${file}#git-credentials" = issued "github-cameron" "forge-token";
      "${file}#context7-api-key" = issued "context7" "third-party-key";
      "${file}#aws-credentials" = issued "aws" "cloud-admin";
      "${file}#tm-source-drive-data-root" = identifier "keystore";
      "${file}#moshi-pairing-token" = issued "moshi" "third-party-key";
      "${file}#nsc-token" = issued "namespace" "third-party-key";
    };
}
