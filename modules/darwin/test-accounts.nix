# The darwin aspect of the test-account relation (lib/test-accounts.nix),
# imported by darwin-workstation. For each record of the host it declares the
# account to nix-darwin, adds its uid to the integration's activation-time
# comparison, removes it from admin at each activation and warns while it
# holds a SecureToken. A host without a record gets none of these.
# fleetObligations.testAccounts judges each record on every darwin machine
# check, and checks.x86_64-linux.test-account-obligations runs that judge
# over a fixture and one mutant per clause.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    hosts
    activationOrder
    dockAppsOf
    macApplications
    perUserMacDefaultsObligations
    ;

  # nix-darwin has no supplementary-group option, and declaring
  # users.groups.admin would make it own a system group, so a snippet removes
  # the membership. Under set -e a failing dseditgroup stops the activation
  # before the deploy record (activationOrder.testAccounts precedes
  # activationOrder.deployRecord).
  adminRemovalFor = account: ''
    if /usr/sbin/dseditgroup -o checkmember -m ${account} admin >/dev/null 2>&1; then
      /usr/sbin/dseditgroup -o edit -d ${account} -t user admin
      echo "test-accounts: removed ${account} from admin"
    fi
  '';

  # Removing a SecureToken takes two typed passwords, so the activation only
  # names the command and never fails on it.
  secureTokenWarningFor = account: admin: ''
    if /usr/sbin/sysadminctl -secureTokenStatus ${account} 2>&1 | /usr/bin/grep -q ENABLED; then
      printf >&2 '\e[1;33mwarning: test account ${account} holds a SecureToken; remove it with: sudo sysadminctl -secureTokenOff ${account} -password - -adminUser ${admin} -adminPassword -\e[0m\n'
    fi
  '';

  # Whether an entry of nix.settings.trusted-users or extra-trusted-users
  # reaches `account`: `*`, the name, its primary group staff (gid 20), the
  # groups macOS gives every local account (everyone, localaccounts), or a
  # declared group that lists it.
  trustsAccount =
    hostConfig: account: entry:
    lib.elem entry [
      "*"
      account
      "@staff"
      "@everyone"
      "@localaccounts"
    ]
    || (
      lib.hasPrefix "@" entry
      && lib.elem account (hostConfig.users.groups.${lib.removePrefix "@" entry}.members or [ ])
    );

  # The judge of a host's configuration against `registry`, the host's
  # flake.fleet.hosts.<host>.testAccounts. The aspect's records must equal
  # `registry`. For each record, the judge gives one line per broken clause:
  # - (1) the recorded uid is the account's and no other account's;
  # - (2) the account is outside the home-manager integration;
  # - (3) the activation removes it from admin and no Nix trust, sudo rule or
  #   declared group reaches it;
  # - (4) the Mac installs every application of its Dock list.
  failuresFor =
    registry: name: hostConfig:
    let
      records = hostConfig.test-accounts.records or { };
    in
    lib.optional (records != registry)
      "${name}: test-accounts.records ${builtins.toJSON records} differs from flake.fleet.hosts.${name}.testAccounts ${builtins.toJSON registry}"
    ++ lib.concatLists (
      lib.mapAttrsToList (
        account: record:
        let
          uid = record.uid;
          declaredUid = hostConfig.users.users.${account}.uid or null;
          sharing = lib.attrNames (
            lib.filterAttrs (n: u: n != account && (u.uid or null) == uid) hostConfig.users.users
          );
          integrated =
            lib.optional (hostConfig.home-manager.users or { } ? ${account}) "home-manager.users.${account}"
            ++ lib.optional (
              hostConfig.hm-sops-bridge.users or { } ? ${account}
            ) "hm-sops-bridge.users.${account}"
            ++ lib.optional (
              hostConfig.launchd.daemons ? "sops-nix-${account}"
            ) "launchd.daemons.sops-nix-${account}"
            ++ lib.optional (
              hostConfig.launchd.daemons ? "org.nix-community.home.launchd-primer.${account}"
            ) "launchd.daemons.org.nix-community.home.launchd-primer.${account}"
            ++ lib.optional (
              hostConfig.environment.etc ? "profiles/per-user/${account}"
            ) "environment.etc.\"profiles/per-user/${account}\""
            ++ lib.optional (hostConfig.system.primaryUser == account) "system.primaryUser";
          authority =
            lib.optional (
              !lib.hasInfix (adminRemovalFor account) hostConfig.system.activationScripts.postActivation.text
            ) "the activation does not remove ${account} from admin"
            ++ map (entry: "nix.settings trusts ${entry}") (
              lib.filter (trustsAccount hostConfig account) (
                hostConfig.nix.settings.trusted-users ++ (hostConfig.nix.settings.extra-trusted-users or [ ])
              )
            )
            ++ lib.optional (lib.hasInfix account (
              hostConfig.security.sudo.extraConfig or ""
            )) "security.sudo.extraConfig names ${account}"
            ++ map (group: "users.groups.${group}.members holds ${account}") (
              lib.attrNames (lib.filterAttrs (_: g: lib.elem account (g.members or [ ])) hostConfig.users.groups)
            );
          missing = lib.filter (
            app: !perUserMacDefaultsObligations.installedOn hostConfig macApplications.${app}.provider
          ) (dockAppsOf account);
        in
        lib.optional (declaredUid != uid || sharing != [ ])
          "${name}: test account ${account} has users.users uid ${builtins.toJSON declaredUid}, recorded ${toString uid}${
            lib.optionalString (
              sharing != [ ]
            ) ", and ${lib.concatStringsSep ", " sharing} also has uid ${toString uid}"
          }"
        ++
          lib.optional (integrated != [ ])
            "${name}: test account ${account} is under the home-manager integration: ${lib.concatStringsSep ", " integrated}"
        ++ lib.optional (
          authority != [ ]
        ) "${name}: test account ${account} keeps authority: ${lib.concatStringsSep "; " authority}"
        ++
          lib.optional (missing != [ ])
            "${name}: test account ${account}'s Dock names ${lib.concatStringsSep ", " missing}, which this Mac does not install"
      ) records
    );
in
{
  flake.lib.testAccountObligations.failures =
    name: failuresFor (hosts.${name}.testAccounts or { }) name;

  fleetObligations.testAccounts = {
    classes = [ "darwin" ];
    inherit (config.flake.lib.testAccountObligations) failures;
  };

  flake.modules.darwin.test-accounts =
    { config, lib, ... }:
    let
      inherit (config.networking) hostName;
      records = config.test-accounts.records;
      accounts = lib.attrNames records;
    in
    {
      options.test-accounts.records = lib.mkOption {
        type = lib.types.raw;
        internal = true;
        default = (hosts.${hostName} or { testAccounts = { }; }).testAccounts;
        defaultText = lib.literalExpression "flake.fleet.hosts.\${networking.hostName}.testAccounts";
        description = "The host's test accounts; fleetObligations.testAccounts fails a host on which they differ from its registry records.";
      };

      config = lib.mkIf (records != { }) {
        users.users = lib.mapAttrs (account: record: {
          inherit (record) uid;
          gid = 20;
          home = "/Users/${account}";
          createHome = true;
          shell = "/bin/zsh";
          description = "Test account";
          isHidden = false;
        }) records;
        users.knownUsers = accounts;

        home-manager-integration.recordedUids = lib.mapAttrs (account: record: {
          inherit (record) uid;
          record = "flake.fleet.hosts.${hostName}.testAccounts.${account}.uid";
        }) records;

        system.activationScripts.postActivation.text = lib.mkOrder activationOrder.testAccounts ''
          # test-accounts: no test account is an administrator or holds a SecureToken
          ${lib.concatMapStrings (
            account: adminRemovalFor account + secureTokenWarningFor account config.system.primaryUser
          ) accounts}
        '';
      };
    };
}
