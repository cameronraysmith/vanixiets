# Each NixOS host's Omnigent worker accounts and their groups, one per
# (owner, host) pair of the worker relation (modules/lib/fleet-workers.nix).
# The uid comes from the pair's record: rootless container access names the
# worker's user manager and runtime directory by it. Darwin worker hosts keep
# their accounts in their own machine modules.
{ config, lib, ... }:
let
  inherit (config.flake.lib) hosts;
  workers = config.flake.fleet.workers;

  # host -> owner -> the pair's record, for NixOS hosts only.
  pairsByHost = lib.zipAttrs (
    lib.concatLists (
      lib.mapAttrsToList (
        owner: worker:
        lib.mapAttrsToList (host: record: { ${host} = { inherit owner record; }; }) (
          lib.filterAttrs (host: _: hosts.${host}.class == "nixos") worker.hosts
        )
      ) workers
    )
  );
in
{
  flake.clan.machines = lib.mapAttrs (
    _: pairs:
    let
      accounts = lib.listToAttrs (
        map (pair: lib.nameValuePair "omnigent-${pair.owner}" pair.record.uid) pairs
      );
    in
    { pkgs, ... }:
    {
      users.users = lib.mapAttrs (user: uid: {
        inherit uid;
        isNormalUser = true;
        home = "/home/${user}";
        homeMode = "0700";
        createHome = true;
        group = user;
        extraGroups = [ ];
        hashedPassword = "!";
        shell = pkgs.bashInteractive;
      }) accounts;
      users.groups = lib.mapAttrs (_: _: { }) accounts;
    }
  ) pairsByHost;
}
