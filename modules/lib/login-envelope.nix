# flake.lib.loginEnvelope: the SSH login keys declared for each account of
# each collecting NixOS host, { host; account; line; }, from the registries
# alone. The loginEnvelope obligation holds every NixOS host's evaluated
# authorized keys to it, per account as sets, and refuses a key source only
# activation reads; initrd SSH keys are outside both.
# The rows the alert reads are
# pkgs.login-envelope-fingerprints.rowsOf flake.lib.loginEnvelope
# (pkgs/by-name/login-envelope-fingerprints).
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    fleetDeployer
    hosts
    observabilityHosts
    shellAndKeysFromUserService
    ;
  inherit (config.flake.lib.commitSigningObligations) loginSources;
  people = config.flake.users;
  instances = config.flake.clan.inventory.instances;

  # The account modules/system/admins.nix gives every NixOS host, in wheel,
  # with the person's login keys; root there takes every wheel account's keys.
  baseAdmin = "crs58";

  # The groups an account's clan user instance gives it; its settings are a
  # module, so they are evaluated to be read.
  groupsOf =
    account:
    (lib.evalModules {
      modules = [
        { freeformType = lib.types.attrsOf lib.types.raw; }
        instances."user-${account}".roles.default.settings
      ];
    }).config.groups or [ ];

  # account -> the lines a NixOS host's configuration gives it.
  linesOn =
    name:
    let
      attached = lib.filter (account: account != baseAdmin && instances ? "user-${account}") (
        lib.attrNames config.flake.fleet.hosts.${name}.users
      );
      humans = {
        ${baseAdmin} = {
          lines = people.${baseAdmin}.meta.sshKeys;
          wheel = true;
        };
      }
      // lib.genAttrs attached (account: {
        lines = lib.optionals (shellAndKeysFromUserService account) people.${account}.meta.sshKeys;
        wheel = lib.elem "wheel" (groupsOf account);
      });
      wheelLines = lib.concatMap (h: h.lines) (lib.filter (h: h.wheel) (lib.attrValues humans));
      deployLines = lib.optionals (lib.elem name fleetDeployer.targets) (
        map (fleetDeployer.targetKeyLine (name == fleetDeployer.deployerHost)) fleetDeployer.sshPublicKeys
      );
      accounts = lib.zipAttrsWith (_: lib.concatLists) [
        (lib.mapAttrs (_: h: h.lines) humans)
        { root = wheelLines; }
        { ${hosts.${name}.deployUser} = deployLines; }
        (lib.optionalAttrs (name == fleetDeployer.deployerHost) {
          ${fleetDeployer.account} = fleetDeployer.requesterLines;
        })
      ];
    in
    lib.filterAttrs (_: lines: lines != [ ]) (lib.mapAttrs (_: lib.unique) accounts);

  collectingHosts = lib.attrNames (
    lib.filterAttrs (_: row: row.collect && row.platform == "nixos") observabilityHosts
  );

  loginEnvelope = lib.concatMap (
    host:
    lib.concatLists (
      lib.mapAttrsToList (
        account: lines:
        map (line: {
          inherit host account line;
        }) lines
      ) (linesOn host)
    )
  ) collectingHosts;

  keyTypes = "(ssh-rsa|ssh-dss|ssh-ed25519|ecdsa-sha2-nistp[0-9]+|sk-ssh-ed25519@openssh\\.com|sk-ecdsa-sha2-nistp256@openssh\\.com)";

  # A key named by its type, the end of its body and its comment, so a
  # message stays readable whatever options precede it.
  label =
    line:
    let
      m = builtins.match "(.*[[:space:]])?${keyTypes}[[:space:]]+([A-Za-z0-9+/]+=*)([[:space:]]+(.*))?" line;
      body = lib.elemAt m 2;
      comment = lib.elemAt m 4;
    in
    if m == null then
      line
    else
      "${lib.elemAt m 1} …${lib.substring (lib.stringLength body - 12) 12 body}"
      + lib.optionalString (comment != null) " (${comment})";

  # Key sources loginSources reports besides accounts. The initrd's is the
  # one kind outside the envelope; any other kind is a failure, so a source
  # loginSources learns is never dropped from the comparison unseen.
  initrdSource = "boot.initrd.network.ssh";
  isAccountSource = s: lib.hasPrefix "users.users." s.source;
  unknownSources =
    name: sources:
    map (source: "${name}: ${source} authorizes keys that are neither an account's nor the initrd's") (
      lib.unique (
        map (s: s.source) (lib.filter (s: !isAccountSource s && s.source != initrdSource) sources.keys)
      )
    );

  # The judge: `declared` is linesOn's result for the host, `sources`
  # loginSources' for its configuration. `unknown` is unknownSources, a
  # parameter so the check can run the judge without it.
  problemsWith =
    unknown:
    {
      name,
      declared,
      sources,
    }:
    let
      evaluated = lib.zipAttrsWith (_: lib.unique) (
        map (s: { ${lib.removePrefix "users.users." s.source} = s.key; }) (
          lib.filter isAccountSource sources.keys
        )
      );
      accounts = lib.unique (lib.attrNames evaluated ++ lib.attrNames declared);
    in
    map (
      source:
      "${name}: ${source} is read only at activation, so its keys cannot be judged against the envelope"
    ) sources.unjudgeable
    ++ unknown name sources
    ++ lib.concatMap (
      account:
      let
        got = evaluated.${account} or [ ];
        want = declared.${account} or [ ];
      in
      map (line: "${name}: ${account} accepts a key the envelope does not declare: ${label line}") (
        lib.subtractLists want got
      )
      ++ map (line: "${name}: ${account} lacks a key the envelope declares: ${label line}") (
        lib.subtractLists got want
      )
    ) accounts;
  problems = problemsWith unknownSources;

  failures =
    name: hostConfig:
    problems {
      inherit name;
      declared = linesOn name;
      sources = loginSources {
        isDarwin = false;
        inherit hostConfig;
      };
    };

in
{
  flake.lib = {
    inherit loginEnvelope;
    loginEnvelopeObligations = {
      inherit
        linesOn
        collectingHosts
        label
        problems
        problemsWith
        failures
        ;
    };
  };

  fleetObligations.loginEnvelope = {
    classes = [ "nixos" ];
    inherit failures;
  };
}
