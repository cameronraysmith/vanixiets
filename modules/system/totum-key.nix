# A machine's own API key for the web app totum, which the coding agents of one
# account there use. The machine's generator makes it, so no person sees or
# copies it: totum gets only the fingerprint, on its page Keys.
#
# The attachments marked `totumKey` (flake.fleet.hosts.<host>.users,
# lib/host-users.nix) are the one record of which machine has a key and which
# account owns the file. From a mark are generated:
# - the entry `vanixiets.secrets.totum-key` of the host, with the files `key`
#   and `fingerprint`. No restartUnits: clan refuses them on darwin;
# - `~/.config/totum/config.json` in that account's home, which names the
#   key's file as "default".
#
# The program totum uses "default" when a command does not name a key.
#
# The fleet obligation `totumKey` fails a marked host whose key is not in the
# repository, so a release cannot name a key that is not there. The order in
# which a key is replaced is in the secrets guide, "A machine's totum key".
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    exportAs
    hosts
    totumAddress
    vars
    ;
  name = "totum-key";

  markedOn =
    host: lib.attrNames (lib.filterAttrs (_: a: a.totumKey) (hosts.${host} or { users = { }; }).users);

  # totum takes `totum_key_` and 64 digits, and knows a key by the SHA-256 of
  # that whole text. The script puts the key in no argument and no environment,
  # where other programs could see it.
  #
  # The fingerprint begins with `sha256:`, and totum's page accepts only
  # this form. Without the prefix, a fingerprint looks just like the digits of a key, and
  # somebody could enter those by mistake.
  generator = pkgs: {
    share = false;
    files.key = {
      secret = true;
      mode = "0400";
    };
    files.fingerprint.secret = false;
    runtimeInputs = [ pkgs.openssl ];
    script = ''
      {
        printf totum_key_
        openssl rand -hex 32 | tr -d '\n'
      } > "$out/key"
      if ! [[ $(< "$out/key") =~ ^totum_key_[0-9a-f]{64}$ ]]; then
        echo "totum-key: openssl did not give 256 random bits" >&2
        exit 1
      fi
      {
        printf sha256:
        sha256sum < "$out/key" | cut -d ' ' -f 1 | tr -d '\n'
      } > "$out/fingerprint"
    '';
  };

  hostModule =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      marked = markedOn config.networking.hostName;
    in
    {
      vanixiets.secrets = lib.mkIf (marked != [ ]) {
        ${name} = lib.recursiveUpdate (generator pkgs) { files.key.owner = lib.head marked; };
      };
    };

  configOf = keyFile: {
    default = {
      address = totumAddress;
      inherit keyFile;
    };
  };

  homeModule =
    { config, ... }:
    {
      xdg.configFile."totum/config.json".text = builtins.toJSON (
        configOf config.vanixiets.secrets.${name}.files.key.path
      );
    };

  # What is wrong with a home's configuration, `text`, for the key at `path`.
  configProblems =
    { text, path }:
    let
      got = builtins.fromJSON text;
      keyFile = got.default.keyFile or "";
    in
    if text == null then
      [ "the home has no totum/config.json" ]
    else
      lib.optional (lib.hasInfix "totum_key_" text) "totum/config.json contains a key"
      ++ lib.optional (!lib.hasPrefix "/" keyFile) "keyFile in totum/config.json is no absolute path"
      ++ lib.optional (
        got != configOf path
      ) "totum/config.json does not name ${path} at ${totumAddress} as default, and nothing else";

  # One host's judgement over plain values. `marked` are its marked accounts.
  # `generator` is the entry as the secret backend resolved it, or null.
  # `groups` are the sops groups that read every secret of the host.
  # `readers` and `fingerprint` are read from the repository, or null.
  # `path` is where the key is delivered, and `text` the home's configuration.
  problemsOf =
    {
      machine,
      marked,
      generator,
      groups,
      readers,
      fingerprint,
      path,
      text,
    }:
    let
      inherit (generator.files) key;
      owner = lib.head marked;
      want = {
        machines = [ machine ];
        groups = [ "custodians" ];
        users = [ ];
      };
    in
    if marked == [ ] then
      lib.optional (
        generator != null
      ) "${machine} declares ${name}, but no account there is marked totumKey"
    else if generator == null then
      [ "${machine} has an account marked totumKey, but does not declare ${name}" ]
    else
      lib.optional generator.share "${name} is shared; each machine has a key of its own"
      ++ lib.optional (
        !key.secret || generator.files.fingerprint.secret
      ) "of ${name}, `key` has to be secret and `fingerprint` public"
      ++ lib.optional (
        key.owner != owner || key.mode != "0400"
      ) "${name}/key belongs to ${key.owner} with mode ${key.mode}, not to ${owner} with 0400"
      ++
        lib.optional (groups != want.groups)
          "the secrets of ${machine} are read by the sops groups ${builtins.toJSON groups}, not by custodians alone"
      ++ (
        if readers == null || fingerprint == null then
          [
            "${name} is not in the repository; `clan vars generate ${machine} --regenerate --generator ${name}` makes it (secrets guide, \"A machine's totum key\")"
          ]
        else
          lib.optional (
            readers != want
          ) "the committed ${name}/key is read by ${builtins.toJSON readers}, not by ${builtins.toJSON want}"
          ++ lib.optional (
            builtins.match "sha256:[0-9a-f]{64}" fingerprint == null
          ) "the committed ${name}/fingerprint is not `sha256:` and 64 hexadecimal digits without a line end"
      )
      ++ configProblems { inherit path text; };

  failures =
    machine: hostConfig:
    let
      marked = markedOn machine;
      entry = hostConfig.vanixiets.secrets.${name} or null;
      file = file: {
        inherit machine file;
        generator = name;
      };
    in
    problemsOf {
      inherit machine marked;
      generator = if entry == null then null else entry.resolved;
      groups = hostConfig.clan.core.sops.defaultGroups;
      readers = if vars.exists (file "key") then vars.recipients (file "key") else null;
      fingerprint =
        if vars.exists (file "fingerprint" // { secret = false; }) then
          vars.public (file "fingerprint")
        else
          null;
      inherit (entry.files.key) path;
      text =
        hostConfig.home-manager.users.${lib.head marked}.xdg.configFile."totum/config.json".text or null;
    };

  exportHost = exportAs {
    key = name;
    names = [ name ];
    module = hostModule;
  };
in
{
  flake.modules.nixos = exportHost;
  flake.modules.darwin = exportHost;
  flake.modules.homeManager.${name} = homeModule;

  flake.attachmentFieldParts.totumKey =
    marked: lib.optional marked config.flake.modules.homeManager.${name};

  flake.lib.totumKey = {
    inherit
      configOf
      failures
      generator
      problemsOf
      ;
  };

  fleetObligations.totumKey = {
    inherit failures;
  };

  flake.secretRotation.secrets."vars:${name}" = {
    origin = "generated";
    place = "totum";
    procedure = "regenerate";
    class = "agent-key";
  };
}
