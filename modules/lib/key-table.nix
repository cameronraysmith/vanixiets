# flake.lib.keyTable: what pkgs/by-name/key-table needs beside the tree's own
# files to make the local page of keys (`just secrets keys`). The attribute
# set includes the reader keys, the public keys that sign or log in, with
# their names and holders, and where the registries admit them. It holds
# public halves only and evaluates no host configuration.
{ config, lib, ... }:
let
  inherit (config) flake;
  inherit (flake.lib)
    fleetConvergence
    fleetDeployer
    hosts
    loginEnvelopeObligations
    personOf
    postgresqlBackup
    tern
    ;
  registry = flake.secretRotation;

  holderOf =
    name: if flake.users ? ${name} || flake.userAliases ? ${name} then personOf name else name;

  # The people, each once: an alias repeats its account's keys.
  people = lib.filterAttrs (name: _: !flake.userAliases ? ${name}) flake.users;

  # The registry entry that records where an SSH key's private half is kept.
  placeOf = {
    crs58-login = "outside:emergency-root-key";
    crs58-attach = "outside:tern-attach-key-pixel11";
    fleet-deployer = "outside:fleet-deployer-ssh-key";
  };
  recordedPlace = id: if placeOf ? ${id} then registry.secrets.${placeOf.${id}}.place else null;

  publicKey =
    {
      name,
      holder,
      key,
      use ? "login",
      place ? null,
      entries ? [ ],
    }:
    {
      inherit
        name
        holder
        key
        use
        place
        entries
        ;
    };
  commentOf = key: lib.concatStringsSep " " (lib.drop 2 (lib.splitString " " key));

  personKeys =
    account: user:
    let
      inherit (user) meta;
      holder = holderOf account;
      worker = "vars:omnigent-${holder}-signing-key/key";
      one =
        name: key: args:
        lib.optional (key != null) (publicKey ({ inherit name holder key; } // args));
    in
    one "Commit signing key" meta.signingKey {
      use = "commits";
      # A person's agents sign with a copy of the person's key.
      entries = [
        "vars:${account}-commit-signing-key/key"
      ]
      ++ lib.optional (flake.fleet.workers ? ${holder}) worker;
    }
    ++ lib.imap1 (
      n: key:
      publicKey {
        name = "Steering key ${toString n}";
        inherit holder key;
        place = "yubikey";
      }
    ) meta.steeringKeys
    ++ one "Login key" meta.loginKeys.current { place = recordedPlace "${account}-login"; }
    ++ one "Login key being withdrawn" meta.loginKeys.previous { }
    ++ map (
      key:
      publicKey {
        name = "Phone login key ${commentOf key}";
        inherit holder key;
        place = "phone";
      }
    ) meta.loginKeys.phones
    ++ map (
      key:
      publicKey {
        name = "Phone terminal key ${commentOf key}";
        inherit holder key;
        place = recordedPlace "${account}-attach";
      }
    ) meta.attachKeys.phones;

  agentKeys = lib.concatLists (
    lib.mapAttrsToList (
      name: r:
      lib.optional (r.sshPublicKey != null) (publicKey {
        name = "Deploy request key";
        holder = "${name}'s agents";
        key = r.sshPublicKey;
        entries = [ "vars:omnigent-${name}-deploy-request/key" ];
      })
    ) fleetDeployer.requesters
  );

  deployerKeys = map (
    key:
    publicKey {
      name = "Fleet deployer's login key (${lib.head (lib.splitString " " key)})";
      holder = "${fleetDeployer.account} on ${fleetDeployer.deployerHost}";
      inherit key;
      place = recordedPlace "fleet-deployer";
    }
  ) fleetDeployer.sshPublicKeys;

  inventoryHosts =
    class: lib.attrNames (lib.filterAttrs (_: h: h.enrolled && h.class == class) hosts);

  # Every login line the registries declare. A Mac's accounts take their
  # person's keys (modules/darwin/darwin-workstation.nix), and its deploy
  # account the fleet deployer's (modules/system/fleet-deploy-target.nix).
  logins =
    lib.concatMap (
      host:
      lib.concatLists (
        lib.mapAttrsToList (
          account:
          map (line: {
            inherit host account line;
          })
        ) (loginEnvelopeObligations.linesOn host)
      )
    ) (inventoryHosts "nixos")
    ++ lib.concatMap (
      host:
      lib.concatMap (
        account: map (line: { inherit host account line; }) flake.users.${account}.meta.sshKeys
      ) (lib.attrNames flake.fleet.hosts.${host}.users)
      ++ lib.optionals (lib.elem host fleetDeployer.targets) (
        map (key: {
          inherit host;
          account = hosts.${host}.deployUser;
          line = fleetDeployer.targetKeyLine false key;
        }) fleetDeployer.sshPublicKeys
      )
    ) (inventoryHosts "darwin");

  terminals = lib.concatLists (
    lib.mapAttrsToList (
      host: record:
      lib.optionals (record.sessionHost != null) (
        map (line: {
          inherit host line;
          inherit (record.sessionHost) account;
        }) (tern.attachLinesOf flake.users.crs58.meta record.sessionHost)
      )
    ) tern.hosts
  );
in
{
  flake.lib.keyTable = {
    readerKeys = lib.mapAttrs (name: k: {
      inherit (k) recipient custody roles;
      holder = holderOf k.holder;
      places = lib.unique (
        lib.concatMap (s: lib.optional (s.store == "outside" && lib.elem name s.unlocks) s.place) (
          lib.attrValues registry.secrets
        )
      );
    }) registry.readerKeys;
    unlocks = lib.mapAttrs (_: s: s.unlocks) (
      lib.filterAttrs (_: s: s.store != "outside" && s.unlocks != [ ]) registry.secrets
    );
    backupRecipients = postgresqlBackup.custodianKeys;
    backupPassword = "vars:postgresql-backup-restic/password";
    publicKeys = lib.concatLists (lib.mapAttrsToList personKeys people) ++ agentKeys ++ deployerKeys;
    releaseSigners = fleetConvergence.signers;
    inherit logins terminals;
    desktops = [
      {
        file = "modules/machines/nixos/pyrite/u2f-keys";
        holders = lib.mapAttrs (account: _: holderOf account) flake.fleet.hosts.pyrite.users;
        use = "answers administrator prompts and the lock screen on pyrite";
      }
    ];
    disk = {
      host = "pyrite";
      holder = holderOf hosts.pyrite.primaryUser;
      passphrase = "vars:zfs/key";
    };
  };
}
