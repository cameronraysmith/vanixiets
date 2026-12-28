# Builds two apps from the sandbox-setup.sh and sandbox-setup-finish.sh
# sidecars. `claude-sandbox-setup` sets up the claude-sandbox profile as root
# in a Claude Code cloud environment. `sandbox-setup` sets up the profile of
# `flake.lib.sandboxSetupProfiles` that SANDBOX_PROFILE names, else antigravity
# in an Antigravity environment, else the one named as the invoking user. When
# none is named, it does nothing.
# Every command the apps call comes from runtimeInputs, except the system's
# sudo and the dev shell warm-up's nix, which is the environment's own. The
# preamble passes the caches and keys from modules/lib/caches.nix explicitly, whatever
# nix.conf says. The warm-up instead accepts the clone's flake configuration,
# as the person's own entry would.
{ config, lib, ... }:
let
  inherit (config.flake.lib.sandboxCaches) hosts substituters publicKeys;

  profiles = config.flake.lib.sandboxSetupProfiles;

  # The profile's A, L, U, H, W and N, one assignment per line.
  assignments = profile: p: [
    "A=${lib.escapeShellArg ''homeConfigurations."${profile}@x86_64-linux".activationPackage.outPath''}"
    "L=${lib.escapeShellArg p.logDirectory}"
    "U=${lib.escapeShellArg p.user}"
    "H=${lib.escapeShellArg p.home}"
    "W=(${lib.escapeShellArgs p.devShells})"
    "N=${lib.escapeShellArg (if p.sessionStartSettings == null then "" else p.sessionStartSettings)}"
  ];

  # Selects the profile sandbox-setup-select.sh names; no profile is named
  # root, so a root-running platform other than Claude Code's activates
  # claude-sandbox only by naming it.
  select = lib.concatLines (
    [
      (builtins.readFile ./sandbox-setup-select.sh)
      "case $profile in"
    ]
    ++ lib.concatLists (
      lib.mapAttrsToList (
        profile: p:
        [ "  ${lib.escapeShellArg profile})" ]
        ++ map (l: "    ${l}") (
          assignments profile p
          ++ [ "repository_context=${lib.boolToString p.repositoryContext}" ]
          ++ lib.optional (
            p.platformPathFiles != [ ]
          ) "put_profiles_on_paths ${lib.escapeShellArgs p.platformPathFiles}"
        )
        ++ [ "    ;;" ]
      ) profiles
    )
    ++ [
      "  *)"
      "    echo \"sandbox-setup: no sandbox profile $profile; known profiles: ${toString (lib.attrNames profiles)}; nothing to do\" >&2"
      "    exit 0"
      "    ;;"
      "esac"
      "echo \"sandbox-setup: setting up profile $profile as $U\""
    ]
  );

  # Runs before the marker, which must stay the last line a run appends to
  # setup.log, and before the warm-up, whose hook run then finds the files.
  composeRepositoryContext = ''
    [ "$repository_context" = false ] || compose_repository_context "$ar" "''${SANDBOX_CLONE:-.}" ${toString config.flake.lib.agentContext.repository.budget}
  '';
in
{
  # Each profile the setup step can activate, with these fields:
  # - `user` and `home`: its activating user and home;
  # - `logDirectory`: the log directory holding setup.log and run.log, which is
  #   also the profile's `vanixiets.sandbox.bootstrapReport.directory`;
  # - `platformPathFiles`: the files its platform takes PATH from, whose PATH=
  #   line sandbox-setup rewrites to name the profile;
  # - `devShells`: the dev shells setup warms in the clone the install step
  #   names;
  # - `sessionStartSettings`: the Claude Code settings file whose SessionStart
  #   hook setup points at its notice when it activates nothing, null where the
  #   install step tells the session instead;
  # - `repositoryContext`: whether setup composes the checkout's AGENTS.md
  #   before it returns, false where the session's own hook does.
  #
  # The `claude-sandbox-setup-script` check holds `user`, `home` and
  # `logDirectory` to the profile.
  flake.lib.sandboxSetupProfiles = {
    claude-sandbox = {
      user = "root";
      home = "/root";
      logDirectory = "/var/log/claude-sandbox-bootstrap";
      platformPathFiles = [ ];
      devShells = [ ];
      sessionStartSettings = "/root/.claude/settings.json";
      repositoryContext = false;
    };
    antigravity = {
      user = "antigravity";
      home = "/home/antigravity";
      logDirectory = "/home/antigravity/.local/state/sandbox-bootstrap";
      # /etc/environment for every agent command, and
      # /etc/antigravity-devbox/environment for a terminal's login shell,
      # through /etc/profile.d/antigravity-devbox.sh.
      platformPathFiles = [
        "/etc/environment"
        "/etc/antigravity-devbox/environment"
      ];
      devShells = [ "default" ];
      sessionStartSettings = null;
      repositoryContext = true;
    };
  };

  # A Claude Code cloud environment's setup box holds only this bootstrap; the
  # `claude-sandbox-setup-script` check holds this copy to lib/caches.nix. ~keep
  #
  #   #!/bin/bash
  #   nix run \
  #     --option substituters 'https://cache.nixos.org https://cache.scientistexperience.net?priority=45' \
  #     --option trusted-public-keys 'cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY= cache.scientistexperience.net-1:N9ZeWasooJLXEwaN+rd4MMyBuGpAtcUAXrEUPBT5cXI=' \
  #     --option accept-flake-config false \
  #     'git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#claude-sandbox-setup'
  #   exit 0

  perSystem =
    {
      pkgs,
      config,
      ...
    }:
    let
      setup =
        name: selection: afterActivation:
        pkgs.writeShellApplication {
          inherit name;
          runtimeInputs = [
            pkgs.coreutils
            pkgs.gawk
            pkgs.git
            pkgs.jq
            pkgs.nix
            pkgs.util-linuxMinimal
          ];
          # Never abort before `exit 0`: a failing setup step stops the session.
          bashOptions = [ ];
          text = ''
            R=https://github.com/cameronraysmith/vanixiets
            C=${lib.escapeShellArg (lib.head (lib.filter (lib.hasPrefix "https://${lib.head hosts}") substituters))}
            S=(${lib.escapeShellArgs substituters})
            K=(${lib.escapeShellArgs publicKeys})
            ${selection}${builtins.readFile ./sandbox-setup-warm.sh}${builtins.readFile ./sandbox-setup-notice.sh}${builtins.readFile ./sandbox-setup.sh}${afterActivation}${builtins.readFile ./sandbox-setup-finish.sh}
          '';

          # Build locally; never ask a remote cache for this path (see
          # apm-context-compile.nix). In the cloud session this wrapper is the
          # one local build, a printf and a shellcheck.
          derivationArgs = {
            preferLocalBuild = true;
            allowSubstitutes = false;
          };
        };
    in
    {
      packages.claude-sandbox-setup = setup "claude-sandbox-setup" (lib.concatLines (
        assignments "claude-sandbox" profiles.claude-sandbox
      )) "";
      packages.sandbox-setup = setup "sandbox-setup" select composeRepositoryContext;

      apps.claude-sandbox-setup = {
        type = "app";
        program = lib.getExe config.packages.claude-sandbox-setup;
      };
      apps.sandbox-setup = {
        type = "app";
        program = lib.getExe config.packages.sandbox-setup;
      };
    };
}
