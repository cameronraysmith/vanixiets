# flake.lib.loginKeyFloor: every host a deploy reaches (fleetDeployer.targets)
# still admits the owner's current login key to root. loginEnvelope compares
# two values of the same registries, so removing the key there passes it.
# Not judged:
# - whether he holds the key declared as current;
# - sshd rules beside the ones read here (a Match block, AllowUsers,
#   PubkeyAuthentication), which loginSources (commit-signing.nix) reports
#   only where they set a key source;
# - the firewall;
# - whether a Mac's sshd runs or admits the account.
{ config, lib, ... }:
let
  inherit (config.flake.lib) fleetDeployer hosts;
  inherit (config.flake.lib.commitSigningObligations) keyMaterial;

  owner = "crs58";

  # The account whose keys must admit the owner, or null when the
  # configuration lets none reach root. On NixOS it is root alone: a wheel
  # account also needs sudo's rules to hold, and root is where clan and the
  # deployer log in. nix-darwin leaves root unmanaged, so on a Mac it is
  # the primary user, through its passwordless sudo rule.
  rootAccount =
    isDarwin: hostConfig:
    if isDarwin then
      let
        user = hostConfig.system.primaryUser;
        rules = map lib.trim (lib.splitString "\n" hostConfig.security.sudo.extraConfig);
      in
      if user != null && lib.elem "${user} ALL=(ALL) NOPASSWD: ALL" rules then user else null
    else if
      lib.elem hostConfig.services.openssh.settings.PermitRootLogin [
        "yes"
        "prohibit-password"
        "without-password"
      ]
    then
      "root"
    else
      null;

  # keyMaterial is a line's first two words, so a line with options before
  # its key (a forced command, the deployer's `from=`) equals no owner key.
  problems =
    {
      name,
      isDarwin,
      hostConfig,
      loginKeys,
    }:
    let
      account = rootAccount isDarwin hostConfig;
      lines = hostConfig.users.users.${account}.openssh.authorizedKeys.keys or [ ];
    in
    if loginKeys.current == null then
      [
        "${name}: ${owner} declares no current login key (loginKeys.current is null), so a deploy would lock him out; to withdraw a compromised key, name another key he holds as current in the same change"
      ]
    else if !isDarwin && !hostConfig.services.openssh.enable then
      [
        "${name}: sshd is off (services.openssh.enable is false), so ${owner}'s current login key reaches nothing"
      ]
    else if account == null then
      [
        "${name}: ${
          if isDarwin then
            "the primary user has no passwordless sudo rule"
          else
            "sshd refuses root's key logins (PermitRootLogin)"
        }, so ${owner}'s current login key does not reach root"
      ]
    else
      lib.optional (!lib.elem (keyMaterial loginKeys.current) (map keyMaterial lines))
        "${name}: ${account} does not accept ${owner}'s current login key without options, so a deploy would lock him out";

  failures =
    name: hostConfig:
    lib.optionals (lib.elem name fleetDeployer.targets) (problems {
      inherit name hostConfig;
      isDarwin = hosts.${name}.class == "darwin";
      inherit (config.flake.users.${owner}.meta) loginKeys;
    });
in
{
  flake.lib.loginKeyFloor = { inherit problems failures; };

  fleetObligations.loginKeyFloor = { inherit failures; };
}
