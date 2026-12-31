# A Tern session host: `tern remote serve --user` as a system unit under one
# account, reached over the tincr mesh only. The session daemon and every shell
# it starts live in this unit's control group, so the limits below bind them, a
# sandbox here would confine them, and KillMode=process is what keeps a deploy's
# restart from ending them. flake.lib.ternRemote.problems judges these
# properties; each host that enables the module asserts it, and
# checks.x86_64-linux.tern-remote runs it over mutants.
{ config, lib, ... }:
let
  inherit (config.flake.lib) mesh tern;
  meshInterface = mesh.interface.nixos;

  # Tern moves a daemon its window starts into the scope
  # app-so.stencil.tern.daemon-<pid>.scope of the user's manager, outside the
  # unit; systemd applies a drop-in for the dash-terminated prefix to it.
  daemonScopeDropIn = "lib/systemd/user/app-so.stencil.tern.daemon-.scope.d/memory.conf";
  dropInName = "tern-daemon-memory";

  # What on a host gives an account root: a sudo rule, wheel's included, the
  # Nix daemon's trust, or the Docker socket's group.
  rootRoutesOf =
    hostConfig: user:
    let
      account = hostConfig.users.users.${user};
      groups = lib.unique (
        [ account.group ]
        ++ account.extraGroups
        ++ lib.attrNames (lib.filterAttrs (_: g: lib.elem user g.members) hostConfig.users.groups)
      );
      sudoNames = rule: map toString (rule.users ++ rule.groups);
      sudoRules = lib.filter (
        rule:
        lib.elem user (map toString rule.users)
        || lib.intersectLists groups (map toString rule.groups) != [ ]
      ) hostConfig.security.sudo.extraRules;
      trusted = lib.intersectLists (
        [
          user
          "*"
        ]
        ++ map (g: "@${g}") groups
      ) (hostConfig.nix.settings.trusted-users or [ ]);
    in
    lib.optional (lib.elem "wheel" groups) "wheel"
    ++ map (rule: "a sudo rule for ${lib.concatStringsSep " " (sudoNames rule)}") sudoRules
    ++ map (name: "the Nix daemon's trusted user ${name}") trusted
    ++ lib.optional (lib.elem "docker" groups) "the docker group";

  factsOf =
    hostConfig:
    let
      cfg = hostConfig.vanixiets.ternRemote;
      unit = hostConfig.systemd.services.tern-remote;
      inherit (hostConfig.networking) firewall;
      dropIn = lib.findFirst (p: (p.name or null) == dropInName) null hostConfig.systemd.packages;
    in
    {
      inherit (cfg)
        port
        user
        uid
        reachesRoot
        ;
      rootRoutes = rootRoutesOf hostConfig cfg.user;
      authorizedKeysFile = builtins.unsafeDiscardStringContext (toString cfg.authorizedKeysFile);
      meshAddress = mesh.addressOf mesh.instance hostConfig.networking.hostName;
      program = builtins.unsafeDiscardStringContext (lib.getExe cfg.package);
      serviceConfig = removeAttrs unit.serviceConfig [
        "ExecStart"
        "ExecStartPre"
      ];
      execStartPre = builtins.unsafeDiscardStringContext (toString unit.serviceConfig.ExecStartPre or "");
      execStart = builtins.unsafeDiscardStringContext unit.serviceConfig.ExecStart;
      runtimeDir = unit.environment.XDG_RUNTIME_DIR or null;
      lang = unit.environment.LANG or null;
      inherit (unit) startLimitIntervalSec stopIfChanged;
      globalPorts = firewall.allowedUDPPorts ++ firewall.allowedTCPPorts;
      interfacePorts = lib.mapAttrs (_: i: i.allowedUDPPorts ++ i.allowedTCPPorts) firewall.interfaces;
      dropInText = if dropIn == null then "" else dropIn.text;
    };

  sandboxKeys = [
    "NoNewPrivileges"
    "ProtectSystem"
    "ProtectHome"
    "CapabilityBoundingSet"
    "PrivateTmp"
  ];

  # One message per property the facts fail.
  problems =
    facts:
    let
      s = facts.serviceConfig;
      has = text: lib.hasInfix text facts.execStart;
      limits = [
        "MemoryMax"
        "MemorySwapMax"
      ];
      openOn = lib.attrNames (lib.filterAttrs (_: ports: lib.elem facts.port ports) facts.interfacePorts);
      unbounded = lib.elem (s.MemoryMax or null) [
        null
        "infinity"
      ];
      sandboxed = lib.filter (k: s ? ${k}) sandboxKeys;
    in
    lib.optional (
      !(lib.hasInfix facts.program facts.execStart && has "remote" && has "serve" && has "--user")
    ) "the unit does not run the package's `tern remote serve --user`"
    ++ lib.optional (
      !has "[${facts.meshAddress}]:${toString facts.port}"
    ) "the unit does not listen on the host's mesh address"
    ++ lib.optional (!has "--authorized-keys") "the unit names no authorized-keys file"
    ++ lib.optional (
      !lib.any (dir: lib.hasPrefix dir facts.authorizedKeysFile) [
        "/etc/"
        "${builtins.storeDir}/"
      ]
    ) "authorizedKeysFile is neither in the store nor under /etc, so the account could add a key to it"
    ++ lib.optional (
      (s.User or null) != facts.user || facts.user == "root"
    ) "the unit does not run as the session account"
    ++ lib.optional (
      facts.runtimeDir != "/run/user/${toString facts.uid}"
    ) "XDG_RUNTIME_DIR is not the account's, so the unit misses a session daemon Tern's window started"
    ++ lib.optional (
      !lib.hasSuffix ''/bin/test" "-O" "/run/user/${toString facts.uid}"'' facts.execStartPre
    ) "the unit starts without testing that the account owns its runtime directory"
    ++ lib.optional (
      (s.KillMode or null) != "process"
    ) "KillMode is not process, so a restart ends every session"
    ++ lib.optional (
      facts.lang != "en_US.UTF-8"
    ) "LANG is not en_US.UTF-8, so the attach record may not read Tern's log"
    ++ lib.optional facts.stopIfChanged "a deploy stops the unit before it starts it again"
    ++ lib.optional (
      (s.Restart or null) != "always" || facts.startLimitIntervalSec != 0
    ) "the unit gives up when the mesh address appears late"
    ++ lib.optional unbounded "the unit has no MemoryMax"
    ++ lib.optional (
      (s.MemorySwapMax or null) != "0"
    ) "MemorySwapMax is not 0, so sessions past the memory limit move into swap instead of ending"
    ++ lib.optional (
      (s.OOMPolicy or null) != "kill"
    ) "OOMPolicy is not kill, so sessions outlive the memory limit in part"
    ++ lib.optional (
      !lib.all (l: lib.hasInfix "${l}=${toString (s.${l} or "")}\n" facts.dropInText) limits
    ) "a session daemon Tern's window started has other memory limits than the unit"
    ++ lib.optional (
      sandboxed != [ ]
    ) "the unit sets ${lib.concatStringsSep ", " sandboxed}, which would confine every session"
    ++
      lib.optional (!facts.reachesRoot && facts.rootRoutes != [ ])
        "reachesRoot is false, but ${facts.user} reaches root through ${lib.concatStringsSep ", " facts.rootRoutes}"
    ++ lib.optional (
      openOn != [ meshInterface ] || lib.elem facts.port facts.globalPorts
    ) "the port is not open on ${meshInterface} alone";
in
{
  flake.lib.ternRemote = {
    inherit
      factsOf
      problems
      meshInterface
      rootRoutesOf
      ;
  };

  flake.modules.nixos.tern-remote =
    {
      config,
      lib,
      pkgs,
      utils,
      ...
    }:
    let
      cfg = config.vanixiets.ternRemote;
      record = tern.hosts.${config.networking.hostName}.sessionHost;
      memory = {
        MemoryMax = cfg.memoryMax;
        # Without it a program past MemoryMax grows on into swap, which is
        # compressed memory on a host with zram, and nothing is killed.
        MemorySwapMax = "0";
        OOMPolicy = "kill";
      };
    in
    {
      options.vanixiets.ternRemote = {
        enable = lib.mkEnableOption "serving this host's Tern sessions over the mesh";
        package = lib.mkPackageOption pkgs "stencil-tern" { };
        user = lib.mkOption {
          type = lib.types.str;
          default = record.account;
          defaultText = lib.literalMD "the account of the host's record in `flake.fleet.tern.hosts`";
          description = "The account the sessions run as; whoever holds a listed key acts as it.";
        };
        reachesRoot = lib.mkOption {
          type = lib.types.bool;
          default = record.reachesRoot;
          defaultText = lib.literalMD "as the host's record in `flake.fleet.tern.hosts` says";
          description = "Whether a session can obtain root on this host. It is declared explicitly to warn anyone who authorizes a key.";
        };
        uid = lib.mkOption {
          type = lib.types.ints.positive;
          default = config.users.users.${cfg.user}.uid;
          defaultText = lib.literalExpression "config.users.users.\${user}.uid";
          description = "The account's user id, naming its runtime directory; set it where the account declares none.";
        };
        listenAddress = lib.mkOption {
          type = lib.types.str;
          default = mesh.addressOf mesh.instance config.networking.hostName;
          defaultText = lib.literalMD "the host's tincr address";
          description = "The IPv6 address to listen on.";
        };
        port = lib.mkOption {
          type = lib.types.port;
          default = 8376;
          description = "The UDP port to listen on.";
        };
        relay = lib.mkOption {
          type = lib.types.enum [ "none" ];
          default = "none";
          description = "The relay that carries sessions for viewers with no direct way here; none is used.";
        };
        authorizedKeysFile = lib.mkOption {
          type = lib.types.path;
          description = "The file listing the only keys that may attach: a store path, or a file under /etc that this configuration writes (environment.etc), not one made by hand.";
        };
        memoryMax = lib.mkOption {
          type = lib.types.str;
          example = "8G";
          description = "Memory limit of the service (MemoryMax). Swap is disabled for it, so all sessions are killed when they exceed the limit.";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = map (message: {
          assertion = false;
          message = "tern-remote: ${message}.";
        }) (problems (factsOf config));

        systemd.services.tern-remote = {
          description = "Tern session service";
          wantedBy = [ "multi-user.target" ];
          # Makes /run/user/<uid>, where the session daemon's socket is, for an
          # account that is not logged in.
          wants = [ "user-runtime-dir@${toString cfg.uid}.service" ];
          after = [ "user-runtime-dir@${toString cfg.uid}.service" ];
          environment = {
            XDG_RUNTIME_DIR = "/run/user/${toString cfg.uid}";
            # Tern translates its log, and flake.lib.ternAttachRecord reads
            # the English one.
            LANG = "en_US.UTF-8";
          };
          path = [
            "/run/wrappers"
            "/etc/profiles/per-user/${cfg.user}"
            "/run/current-system/sw"
          ];
          stopIfChanged = false;
          startLimitIntervalSec = 0;
          serviceConfig = memory // {
            User = cfg.user;
            # Fails for a uid that is not the account's, and for a directory
            # that is missing.
            ExecStartPre = utils.escapeSystemdExecArgs [
              (lib.getExe' pkgs.coreutils "test")
              "-O"
              "/run/user/${toString cfg.uid}"
            ];
            ExecStart = utils.escapeSystemdExecArgs [
              (lib.getExe cfg.package)
              "remote"
              "serve"
              "--user"
              "--listen"
              "[${cfg.listenAddress}]:${toString cfg.port}"
              "--relay"
              cfg.relay
              "--authorized-keys"
              cfg.authorizedKeysFile
            ];
            KillMode = "process";
            Restart = "always";
            RestartSec = 5;
          };
        };

        systemd.packages = [
          (
            pkgs.writeTextDir daemonScopeDropIn ''
              [Scope]
              MemoryMax=${memory.MemoryMax}
              MemorySwapMax=${memory.MemorySwapMax}
              OOMPolicy=kill
            ''
            // {
              name = dropInName;
            }
          )
        ];

        networking.firewall.interfaces.${meshInterface}.allowedUDPPorts = [ cfg.port ];
      };
    };
}
