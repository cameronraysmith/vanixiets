# SSH client configuration with platform-aware defaults and zerotier network
# Integrates:
# - includes (colima, augment, orbstack, custom_config)
# - zerotier network hosts
# - security key handling (FIDO/U2F)
{ config, lib, ... }:
let
  inherit (config.flake.lib) hosts;

  # Login per member reachable over ssh: every NixOS and darwin host, plus
  # each phone's Termux sshd (port 8022; Termux accepts any username).
  # Written by hand, since a NixOS host has no admin attachment to derive a
  # login from; checks.x86_64-linux.host-list-keys compares its keys with
  # the registry's hosts through flake.lib.sshLogins.
  logins = {
    cinnabar.User = "cameron";
    electrum.User = "cameron";
    blackphos.User = "crs58";
    stibnite.User = "crs58";
    argentum.User = "cameron";
    rosegold.User = "cameron";
    galena.User = "cameron";
    scheelite.User = "cameron";
    magnetite.User = "cameron";
    pyrite.User = "cameron";
    pixel7 = {
      Port = 8022;
      User = "termux";
    };
    pixel11 = {
      Port = 8022;
      User = "termux";
    };
  };

  # One block per login under a host name: HostName is the member's address
  # on that network, and hosts whose keys are pinned in known_hosts
  # (modules/system/ssh-known-hosts.nix; not the phone) look the key up under
  # that name.
  blocksNamed =
    hostName: address: members:
    lib.mapAttrs' (
      name: login:
      lib.nameValuePair (hostName name) (
        {
          HostName = address hosts.${name};
        }
        // login
        // lib.optionalAttrs (hosts.${name}.class != "android") { HostKeyAlias = hostName name; }
      )
    ) members;

  # ZeroTier blocks, `<name>.zt`, for the hosts that are ZeroTier members,
  # until ZeroTier is retired.
  ztBlocks = blocksNamed (name: "${name}.zt") (host: host.zerotier.address) (
    lib.filterAttrs (name: _: hosts.${name}.zerotier != null) logins
  );

  # Mesh blocks under each member's canonical name.
  meshBlocks = blocksNamed (name: hosts.${name}.fqdn) (host: host.address) logins;

  # Key exchange names OpenSSH 9.9 introduced.
  pqKex = [
    "mlkem768x25519-sha256"
    "sntrup761x25519-sha512"
  ];
  pqKexMinimum = "9.9";

  # The version of the ssh client that reads a home's configuration: the
  # recorded /usr/bin/ssh on a Mac, the packaged openssh on a NixOS host,
  # null for a standalone home or a host the registry does not know.
  sshClientVersion =
    osConfig:
    let
      host = if osConfig == null then null else hosts.${osConfig.networking.hostName} or null;
    in
    if host == null then
      null
    else if host.class == "nixos" then
      osConfig.programs.ssh.package.version
    else
      host.sshClientVersion;

  # Every Host block whose KexAlgorithms names a 9.9 algorithm, unless the
  # client is known to be 9.9 or later. A `-` list is not validated by ssh.
  pqKexProblems =
    { settings, version }:
    let
      value =
        block:
        let
          v = block.data.KexAlgorithms or "";
        in
        if lib.isList v then lib.concatStringsSep "," v else toString v;
      names = v: lib.splitString "," (lib.removePrefix "^" (lib.removePrefix "+" v));
      offending = lib.attrNames (
        lib.filterAttrs (
          _: block:
          let
            v = value block;
          in
          !(lib.hasPrefix "-" v) && lib.any (n: lib.elem n pqKex) (names v)
        ) settings
      );
      reason =
        if version == null then
          "no ssh client version is recorded for this home's host"
        else
          "the host's ssh client is ${version}";
    in
    lib.optionals (version == null || lib.versionOlder version pqKexMinimum) (
      map (
        block:
        "Host ${block} sets KexAlgorithms names an ssh older than ${pqKexMinimum} refuses, and ${reason}"
      ) offending
    );
in
{
  flake.lib.sshLogins = logins;
  flake.lib.sshPqKexProblems = pqKexProblems;

  flake.modules.homeManager.core =
    {
      pkgs,
      lib,
      config,
      osConfig ? null,
      ...
    }:
    let
      clientVersion = sshClientVersion osConfig;
    in
    {
      assertions =
        map
          (message: {
            assertion = false;
            message = "programs.ssh: ${message}";
          })
          (pqKexProblems {
            inherit (config.programs.ssh) settings;
            version = clientVersion;
          });

      programs.ssh = {
        enable = true;

        # explicitly disable home-manager's default config
        enableDefaultConfig = false;

        # include ordered external SSH configurations
        includes = [
          # Custom user config (highest priority for overrides)
          "${config.home.homeDirectory}/.ssh/custom_config"
        ]
        ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
          # Darwin-specific includes
          "${config.home.homeDirectory}/.config/colima/ssh_config"
          "${config.home.homeDirectory}/.orbstack/ssh/config"
        ];

        # programs.ssh.settings replaces the deprecated programs.ssh.matchBlocks
        # (home-manager RFC 42 SSH refactor). Each block is keyed by host or match
        # pattern; directive bodies use upstream OpenSSH PascalCase directive names.
        # The "*" block is special-cased by home-manager to always render last, so
        # its values act as the lowest-priority defaults.
        settings = {
          # Security keys (FIDO/U2F) must NOT be auto-added to the agent.
          # Expressed as a Match-exec block via the `header` option, which carries
          # the match expression (including the interpolated home directory).
          # Because "*" always renders last, this AddKeysToAgent override wins over
          # the global default below.
          "sk-keys" = {
            header = ''Match exec "sh -c 'test -e ${config.home.homeDirectory}/.ssh/id_*_sk 2>/dev/null'"'';
            AddKeysToAgent = "no";
          };

        }
        // ztBlocks
        // meshBlocks
        // {
          # Wildcard for all zerotier hosts
          "*.zt" = {
            # Enable compression for zerotier (encrypted tunnel over encrypted tunnel)
            Compression = true;
            # Keepalive for NAT traversal
            ServerAliveInterval = 60;
            ServerAliveCountMax = 3;
          };

          # ====================
          # Global Defaults (always rendered last)
          # ====================

          "*" = {
            # The agent (SSH_AUTH_SOCK), AddKeysToAgent and per-host key pins
            # are set by modules/home/core/ssh-identity.nix. Without a pin,
            # identities come from the agent, so no IdentityFile is needed on
            # hosts that lack the default key files.

            # security defaults
            ForwardAgent = false; # override per-host as needed
            Compression = false; # override for zerotier hosts
            HashKnownHosts = false;
            UserKnownHostsFile = "~/.ssh/known_hosts";

            # connection persistence defaults
            ControlMaster = "no";
            ControlPath = "~/.ssh/master-%r@%n:%p";
            ControlPersist = "no";

            # keepalive (disabled by default, enable per-host)
            ServerAliveInterval = 0;
            ServerAliveCountMax = 3;
          }
          # The caret prepends, so a server offering neither hybrid still
          # connects with the platform's defaults. An ssh older than 9.9
          # refuses every connection on reading these names, in any Host
          # block, so the setting is gated on the client version.
          // lib.optionalAttrs (clientVersion != null && lib.versionAtLeast clientVersion pqKexMinimum) {
            KexAlgorithms = "^" + lib.concatStringsSep "," pqKex;
          }
          # macOS-specific options.
          # Note: UseKeychain removed - only works with Apple's SSH, not Nix OpenSSH;
          # we use the Bitwarden SSH agent via SSH_AUTH_SOCK instead.
          // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
            # XAuthLocation for X11 forwarding (XQuartz)
            XAuthLocation = "/opt/X11/bin/xauth";
          };
        };
      };
    };
}
