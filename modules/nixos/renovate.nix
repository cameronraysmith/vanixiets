# Self-hosted Renovate on magnetite for sciexp/ironstar and later also for this
# repository (openspec change stand-up-renovate-on-magnetite).
#
# What merges there is brought back into sciexp/orbifold, from which both are
# written and where a person's session judges it. The token of a run is asked for
# with the names in `repositories`, so it opens these alone, whatever else the
# GitHub App is installed on. GitHub's answer lists what the token opens; a list
# with more or less, or none, ends the run before Renovate starts.
# Where its rules let a request merge by itself, Renovate's token is in effect
# the right to write that public main, so nothing else runs under its user.
# Each repository holds its rules in .github/renovate.json, where it can also
# switch Renovate off. This one does; its rules wait in
# modules/lib/renovate-rules.json.
#
# One run can serve several repositories of the installation. Another one joins
# with a line in modules/lib/renovate-settings.nix, once the App is installed on
# it too: GitHub refuses a token for a name that the installation lacks, and the
# run fails.
#
# Credential generator catalog:
#   - renovate-github-app-secret-key/key.pem: manual `clan vars set` (GitHub App PEM)
#
# The generator is declared unconditionally so that `clan vars set` can
# resolve it in magnetite's evaluated configuration; the unit and timer
# settings below sit behind services.renovate.enable.
#
# The key stays at the default root ownership. Only the privileged (`+`)
# ExecStartPre reads it, to mint a one-hour installation token per run into
# the unit's RuntimeDirectory, from which the main script puts it into
# RENOVATE_TOKEN and the helper of `tokenlessGit` hands it to git. Post-upgrade
# tasks run under Renovate's uid and could read it there, as they could read
# it in the clone's .git/config, where Renovate otherwise writes it. The module's
# own `credentials` option is not used: LoadCredential is read at unit start,
# before any ExecStartPre, so it could carry only the key itself, and every
# post-upgrade task child, which runs repository code under Renovate's uid,
# would then reach it. No restartUnits: each timer run reads the key afresh.
#
# Token lifetime: an installation token expires an hour after it is minted
# and Renovate never refreshes it, so RuntimeMaxSec stops a run at 55 minutes
# and every run mints a new token.
#
# Cadence (openspec automate-package-version-bumps design D7): the timer
# fires hourly at :17 plus up to 10 minutes of RandomizedDelaySec, and a run
# stops at 55 minutes, so a run never outlives its token. While a run is still
# active, systemd does not start the unit. prCommitsPerRunLimit 4 caps the
# commits a run pushes, which with hourly runs matches the pin rule's
# prHourlyLimit of 4 in modules/lib/renovate-rules.json.
#
# Allowlist coupling: allowedCommands below is the only set of commands
# Renovate may run as post-upgrade tasks. A refused command still produces a
# pushed, incomplete commit, so the flake check renovate-allowed-commands
# requires every postUpgradeTasks command in modules/lib/renovate-rules.json to match
# one of these patterns.
#
# Tool coupling: tasks see only PATH and HOME, so every tool they need comes
# through runtimePackages. Their bun is the repository's toolchain bun (the
# one the default dev shell carries), asserted equal to package.json's
# packageManager, since a different bun can rewrite bun.lock differently.
#
# Token on argv: every local user can read a command line through
# /proc/<pid>/cmdline, so the token must be on none. Renovate before 44.258.1
# hands it to `nix` as an argument, so an assertion refuses any older package.
# To git, Renovate hands it inside the URL, in two ways. In the clone's own URL,
# which gitUrl = "ssh" avoids: that URL holds no token, and git turns it into an
# HTTPS one. And in rules that Renovate puts into the environment of git, by
# which git writes the token into every URL of github.com, those that cargo
# fetches included: `tokenlessGit` takes them out. The credential helper then
# gives git the token over a pipe. vmTests.x86_64-linux.renovate-token looks for
# a planted token from another account, with and without this.
#
# The service runs pkgs/by-name/renovate, which follows upstream releases
# through its pin and is withheld from the fleet overlay so no other consumer
# of pkgs.renovate moves with it.
#
# Hazard if the key is ever removed: `clan machines update` runs every
# missing generator for every machine before deploying anything, and this
# script exits non-zero, so deploys fail until the key is set again.
{ config, withSystem, ... }:
let
  inherit (config.flake.lib) renovateSettings;
in
{
  customPackageExcludes = [ "renovate" ];

  flake.modules.nixos.renovate =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.services.renovate;
      gen = config.vanixiets.secrets;
      # GitHub App sciexp-renovate, which belongs to sciexp, and its installation
      # there. Identifiers, not secrets.
      appId = 6452596;
      installationId = 199089851;
      mintToken = pkgs.writeShellApplication {
        name = "renovate-mint-token";
        runtimeInputs = [
          pkgs.gh-token
          pkgs.coreutils
          pkgs.curl
          pkgs.gnused
          pkgs.jq
        ];
        # gh-token cannot ask for a token of some repositories only, so it signs the
        # request and curl sends it. What it signed is on no command line, nor is the
        # answer, which holds the token.
        text = ''
          served=${lib.escapeShellArg (builtins.toJSON cfg.settings.repositories)}
          umask 077
          gh-token generate --jwt --duration 9 --app-id ${toString appId} \
            --key ${gen.renovate-github-app-secret-key.files."key.pem".path} |
            sed 's/^/Authorization: Bearer /' |
            curl -sSf -X POST -H @- \
              -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' \
              -d ${
                lib.escapeShellArg (builtins.toJSON { repositories = map baseNameOf cfg.settings.repositories; })
              } \
              https://api.github.com/app/installations/${toString installationId}/access_tokens |
            jq -er --argjson served "$served" '
              def names: if length == 0 then "none" else join(", ") end;
              ([.repositories[]?.full_name] | sort) as $opens
              | if $opens == ($served | sort) then .token
                else error("GitHub names as open to this token: \($opens | names); wanted: \($served | names)")
                end' > /run/renovate/token
          chown --reference=/run/renovate /run/renovate/token
          echo "this run's token opens: $(jq -r 'join(", ")' <<<"$served")"
        '';
      };
      gitCredential = pkgs.writeShellScript "renovate-git-credential" ''
        [ "$1" = get ] || exit 0
        printf 'username=x-access-token\npassword=%s\n' "$(</run/renovate/token)"
      '';
      gitConfig = pkgs.writeText "renovate-gitconfig" ''
        [url "https://github.com/"]
          insteadOf = git@github.com:
          insteadOf = ssh://git@github.com/
        [credential "https://github.com"]
          helper = ${gitCredential}
      '';
      tokenlessGit = pkgs.writeShellScriptBin "git" ''
        unset GIT_CONFIG_COUNT "''${!GIT_CONFIG_KEY_@}" "''${!GIT_CONFIG_VALUE_@}"
        export GIT_CONFIG_SYSTEM=${gitConfig}
        exec ${lib.getExe pkgs.git} "$@"
      '';
      repoBun = withSystem pkgs.stdenv.hostPlatform.system ({ pkgs, ... }: pkgs.bun);
      serviceRenovate = withSystem pkgs.stdenv.hostPlatform.system (
        { config, ... }: config.packages.renovate
      );
      packageManagerBun = lib.removePrefix "bun@" (lib.importJSON ../../package.json).packageManager;
    in
    {
      vanixiets.secrets.renovate-github-app-secret-key = {
        files."key.pem".deploy = cfg.enable;
        script = ''
          echo "renovate GitHub App private key: populate via clan vars set" >&2
          exit 1
        '';
      };

      services.renovate = {
        enable = true;
        package = serviceRenovate;
        schedule = "*-*-* *:17:00";
        runtimePackages = [
          config.nix.package
          repoBun
          pkgs.bash
          # Renovate itself runs `cargo update` for ironstar's Cargo.lock.
          pkgs.cargo
        ];
        settings = {
          platform = "github";
          gitUrl = "ssh";
          autodiscover = false;
          onboarding = false;
          requireConfig = "required";
          binarySource = "global";
          repositoryCache = "enabled";
          prCommitsPerRunLimit = 4;
          inherit (renovateSettings) allowedCommands repositories;
        };
      };

      assertions = lib.mkIf cfg.enable [
        {
          assertion = cfg.settings.repositories != [ ];
          message = "renovate: no repository is served, and a token asked for without a name could open all that the App is installed on; set enable = false instead";
        }
        {
          assertion = installationId != null;
          message = "renovate: installationId is null; install the App at sciexp, on each of the repositories above, and put the installation's number here";
        }
        {
          assertion = repoBun.version == packageManagerBun;
          message = "renovate: task bun ${repoBun.version} differs from package.json packageManager bun@${packageManagerBun}; a different bun can rewrite bun.lock";
        }
        {
          assertion = lib.versionAtLeast pkgs.cargo.version "1.100";
          message = "renovate: cargo ${pkgs.cargo.version} takes the crates that only come along at any age; it holds them to minimumReleaseAge from 1.100 on";
        }
        {
          assertion = lib.versionAtLeast cfg.package.version "44.258.1";
          message = "renovate: ${cfg.package.version} passes the GitHub token to nix on the command line; the service needs 44.258.1 or later";
        }
      ];

      systemd.services.renovate = lib.mkIf cfg.enable {
        # Before the module's own git.
        path = lib.mkBefore [ tokenlessGit ];
        script = lib.mkBefore ''
          RENOVATE_TOKEN="$(< /run/renovate/token)"
          export RENOVATE_TOKEN
        '';
        serviceConfig = {
          ExecStartPre = [ "+${lib.getExe mintToken}" ];
          RuntimeDirectory = "renovate";
          RuntimeDirectoryMode = "0700";
          RuntimeMaxSec = "55min";
          Nice = 10;
          CPUWeight = 20;
          IOWeight = 20;
          MemoryHigh = "4G";
          MemoryMax = "8G";
        };
      };

      systemd.timers.renovate = lib.mkIf cfg.enable {
        timerConfig.RandomizedDelaySec = "10min";
      };
    };

  flake.secretRotation.secrets."vars:renovate-github-app-secret-key" = {
    origin = "issued";
    place = "github-cameron";
    procedure = "reissue-set";
    class = "app-key";
    overlap = true;
  };
}
