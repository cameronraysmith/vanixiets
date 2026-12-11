# public key values should be set in user modules via sops.templates
{ config, ... }:
let
  cinnabarFqdn = config.flake.lib.hosts.cinnabar.fqdn;
in
{
  flake.modules.homeManager.development-radicle =
    {
      pkgs,
      flake,
      config,
      lib,
      ...
    }:
    let
      radHome = "${config.home.homeDirectory}/.radicle";
      nodeArgv = [
        (lib.getExe' pkgs.radicle-node "radicle-node")
        "--force"
      ];
      nodeEnv.RAD_HOME = radHome;
      # radicle-node 1.10.3 spins a core on any peer that resets or half-closes
      # its connection, until the stale-peer reaper drops that peer about two
      # minutes later (fixed by heartwood commit 2f930e3561, in no release yet),
      # so the node runs on every other version only.
      nodeRuns = pkgs.radicle-node.version != "1.10.3";
    in
    {
      sops.secrets.ssh-signing-key.path = "${radHome}/keys/radicle";

      programs.radicle = {
        enable = true;
        uri.rad.browser.enable = false;
        settings = {
          publicExplorer = "https://app.radicle.xyz/nodes/$host/$rid$path";

          node = {
            alias = config.home.username;
            listen = [ ];

            # Dial only the configured connect peers, which include preferredSeeds
            # (radicle-node main.rs:343) and keep their reconnect backoff. In dynamic
            # mode 1.10.3 redials gossip-learned addresses with no backoff, and an
            # IPv6 address stored with type dns never records its attempt
            # (store.rs:350-366), so on a host without an IPv6 route the node spins a
            # core, floods the journal and cannot reach SIGTERM until it is killed.
            peers.type = "static";
          };

          preferredSeeds = [
            "z6MkjAoHXtb7qQdVn1fDhiaQ4UGk1CmGNApYXKPP9dDSy68E@${cinnabarFqdn}:8776"
            "z6MksmpU5b1dS7oaqF2bHXhQi1DWy2hB7Mh9CuN7y1DN6QSz@seed.radicle.dev:8776"
            "z6MkrLMMsiPWUcNPHcRajuMi9mDfYckSoJyPwwnknocNYPm7@iris.radicle.network:8776"
            "z6Mkmqogy2qEM2ummccUthFEaaHvyYmYBYh3dbe9W4ebScxo@rosa.radicle.network:8776"
          ];
        };
      };

      # Signing key: sops.secrets.ssh-signing-key decrypts to ~/.radicle/keys/radicle.
      # Same key serves radicle node identity, git signing, and jj signing.
      # Public key deployed via user module (e.g. modules/home/users/crs58/).

      # State only a running node maintains, such as the COB cache that
      # Radicle Desktop requires to be current, never exists unless a node
      # runs, so the user's service manager keeps one running. The node
      # migrates that cache itself on start, and the sops key is unencrypted,
      # so it needs neither `rad cob migrate` nor RAD_PASSPHRASE. The key is
      # rendered by sops-nix's own user agent or unit. systemd orders the node
      # after that oneshot unit; launchd cannot, so at login the node may find
      # no key, exit non-zero, and be relaunched after ThrottleInterval. On
      # both platforms the 30s retry spaces out permanent failures, and a
      # clean `rad node stop` exits zero and stays stopped. --force clears a
      # control socket left by a node that did not shut down cleanly, which
      # the supervisor's single instance makes safe.
      launchd.agents.radicle-node = lib.mkIf (pkgs.stdenv.hostPlatform.isDarwin && nodeRuns) {
        enable = true;
        domain = "user";
        config = {
          ProgramArguments = nodeArgv;
          EnvironmentVariables = nodeEnv;
          RunAtLoad = true;
          KeepAlive.SuccessfulExit = false;
          ThrottleInterval = 30;
          ProcessType = "Background";
          StandardOutPath = "${config.home.homeDirectory}/Library/Logs/radicle-node.log";
          StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/radicle-node.log";
        };
      };

      systemd.user.services.radicle-node = lib.mkIf (pkgs.stdenv.hostPlatform.isLinux && nodeRuns) {
        Unit = {
          Description = "Radicle node";
          After = [ "sops-nix.service" ];
          Wants = [ "sops-nix.service" ];
          # The node reads config.json only at startup; embedding its store path
          # changes the unit whenever the config does, so activation restarts it.
          X-Restart-Triggers = [ "${config.home.file.".radicle/config.json".source}" ];
        };
        Service = {
          ExecStart = lib.escapeShellArgs nodeArgv;
          Environment = lib.mapAttrsToList (name: value: "${name}=${value}") nodeEnv;
          Restart = "on-failure";
          RestartSec = 30;
        };
        Install.WantedBy = [ "default.target" ];
      };
    };
}
