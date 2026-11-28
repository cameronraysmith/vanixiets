# The omnigraph-access clan service's token name and judges. `problems` is
# what the declared inventory must satisfy, asserted in machines.nix: each
# instance names one person and one server, and its clients are hosts of that
# person. `failures` is the fleet obligation `omnigraphAccess`: an attachment
# of the person owns a declared entry and its home reads it as the server
# target's file, and the server's actor reads it.
{ config, lib, ... }:
let
  flakeLib = config.flake.lib;
  inherit (flakeLib) accountOf;

  omnigraphTokenGenerator = person: "${accountOf person}-omnigraph-token";

  instances = lib.filterAttrs (
    _: instance:
    (instance.module.name or null) == "omnigraph-access" && (instance.module.input or null) == "self"
  ) config.flake.clan.inventory.instances;

  # The person both roles' declared settings name, or null when they name
  # none or several; per-machine settings are not read, so an instance sets
  # the person on the roles.
  personOf =
    instance:
    let
      persons = lib.unique (
        lib.concatMap
          (role: flakeLib.inventorySettingValues "person" (instance.roles.${role}.settings or { }))
          [
            "server"
            "client"
          ]
      );
    in
    if lib.length persons == 1 then lib.head persons else null;
  membersOf = instance: role: flakeLib.inventoryMembers instance role;

  # The accounts of `person` among `accounts`: the person's account, or an alias of it.
  accountsOfPerson = person: lib.filter (account: accountOf account == accountOf person);

  hostsOfPerson =
    person:
    lib.sort lib.lessThan (
      lib.unique (
        lib.concatMap flakeLib.hostsOfAccount (
          accountsOfPerson person (lib.attrNames config.flake.users ++ lib.attrNames config.flake.userAliases)
        )
      )
    );

  problems = lib.concatLists (
    lib.mapAttrsToList (
      name: instance:
      let
        person = personOf instance;
        servers = membersOf instance "server";
        strangers = lib.subtractLists (hostsOfPerson person) (membersOf instance "client");
      in
      lib.optional (person == null)
        "omnigraph-access instance ${name}: roles.server.settings.person and roles.client.settings.person must name one person"
      ++
        lib.optional (lib.length servers != 1)
          "omnigraph-access instance ${name}: the server role has ${toString (lib.length servers)} machines, not one"
      ++
        lib.optional (person != null && strangers != [ ])
          "omnigraph-access instance ${name}: client ${lib.concatStringsSep ", " strangers} carries no attachment of ${person} (flake.fleet.hosts.<host>.users)"
    ) instances
  );

  # One instance's judgement of one host: `server` is the instance's server
  # host, after which the homes name their target.
  instanceFailures =
    {
      instanceName,
      person,
      server,
      name,
      hostConfig,
    }:
    let
      generator = omnigraphTokenGenerator person;
      entry = hostConfig.vanixiets.secrets.${generator} or null;
      declared = entry != null;
      path = entry.files.token.path;
      owner = entry.resolved.files.token.owner;
      accounts = accountsOfPerson person (lib.attrNames hostConfig.home-manager-integration.attachments);
      owned = declared && lib.elem owner accounts;
      omnigraph = hostConfig.home-manager.users.${owner}.programs.omnigraph;
      source = omnigraph.settings.targets.${server}.auth.source.file or null;
      actorFile = hostConfig.services.omnigraph.extraBearerTokenFiles.${person} or null;
    in
    lib.optional (declared && !owned)
      "${instanceName}: ${generator}/token is owned by ${owner}, which is no attachment of ${person} on ${name} (${lib.concatStringsSep ", " accounts})"
    ++
      lib.optional (owned && !omnigraph.enable)
        "${instanceName}: ${owner}'s home on ${name} owns ${generator}/token but has no programs.omnigraph.enable"
    ++
      lib.optional (owned && omnigraph.enable && source != path)
        "${instanceName}: ${owner}'s home on ${name} reads target ${server}'s token from ${builtins.toJSON source}, not ${generator}/token at ${path}"
    ++
      lib.optional (name == server && (!declared || actorFile != path))
        "${instanceName}: services.omnigraph.extraBearerTokenFiles.${person} on ${name} is ${builtins.toJSON actorFile}, not ${generator}/token${lib.optionalString declared " at ${path}"}";

  failures =
    name: hostConfig:
    lib.concatLists (
      lib.mapAttrsToList (
        instanceName: instance:
        instanceFailures {
          inherit instanceName name hostConfig;
          person = personOf instance;
          server = lib.head (membersOf instance "server");
        }
      ) instances
    );
in
{
  flake.lib = {
    inherit omnigraphTokenGenerator;
    omnigraphAccess = {
      inherit
        instances
        personOf
        hostsOfPerson
        problems
        instanceFailures
        failures
        ;
    };
  };

  fleetObligations.omnigraphAccess = {
    inherit failures;
  };
}
