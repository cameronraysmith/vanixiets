# A person's own omnigraph bearer token. Every member declares the shared
# entry `<account>-omnigraph-token`; on a client the host's own attachment of
# the person owns it, so their home there can read it, and the server adds the
# person as an actor reading the same file. The role lists are the one record
# of where the token lives. No restartUnits: clan refuses them on darwin; a new
# file path restarts omnigraph-server through its credentials, but a token
# regenerated in place needs a manual restart.
{ config, ... }:
let
  nixosModules = config.flake.modules.nixos;
  darwinModules = config.flake.modules.darwin;
  inherit (config.flake.lib) accountOf omnigraphTokenGenerator;
in
{
  flake.clan.modules.omnigraph-access =
    { lib, ... }:
    let
      interface = {
        options.person = lib.mkOption {
          type = lib.types.str;
          description = "The person the identity belongs to, a flake.users name or alias; the server's actor carries this name.";
        };
      };

      # One definition for every member and both classes: clan compares a
      # shared generator's files, prompts, dependencies and validation across
      # machines and lets only owner, group and mode differ. Keyed, so a
      # machine holding both roles declares it once.
      tokenEntry = person: {
        key = "vanixiets/omnigraph-access-token/${person}";
        imports = [
          (
            { pkgs, ... }:
            {
              vanixiets.secrets.${omnigraphTokenGenerator person} = {
                share = true;
                files.token.mode = "0400";
                runtimeInputs = [ pkgs.openssl ];
                script = ''
                  printf '%s' "$(openssl rand -hex 32)" > "$out/token"
                '';
              };
            }
          )
        ];
      };

      # The token file's owner on a client: the host's one attachment of the
      # person (crs58 on stibnite, cameron elsewhere). With none, the file
      # stays root's and the omnigraphAccess obligation fails the host.
      clientModule =
        secrets: person:
        { config, lib, ... }:
        let
          owners = lib.filter (account: accountOf account == accountOf person) (
            lib.attrNames config.home-manager-integration.attachments
          );
        in
        {
          imports = [
            secrets
            (tokenEntry person)
          ];
          vanixiets.secrets.${omnigraphTokenGenerator person}.files.token.owner = lib.mkIf (owners != [ ]) (
            if lib.length owners == 1 then
              lib.head owners
            else
              throw "omnigraph-access: ${config.networking.hostName} attaches ${person} as ${lib.concatStringsSep " and " owners}; the token file can have one owner"
          );
        };
    in
    {
      _class = "clan.service";
      manifest = {
        name = "omnigraph-access";
        description = "A person's own bearer token for the omnigraph server, delivered to their homes";
        categories = [ "System" ];
        readme = ''
          `server` adds the instance's person to omnigraph-server as a
          bearer-token actor named by the person, reading the shared
          `<account>-omnigraph-token` var; the applied policies decide what
          the actor may do. `client` delivers the same var to the host's
          attachment of the person, whose home names the file as the token
          source of its omnigraph target.
        '';
      };

      roles.server = {
        description = "Serves the person's token as an omnigraph bearer-token actor";
        inherit interface;
        perInstance =
          { settings, ... }:
          {
            nixosModule =
              { config, ... }:
              {
                imports = [
                  nixosModules.secrets
                  (tokenEntry settings.person)
                ];
                services.omnigraph.extraBearerTokenFiles.${settings.person} =
                  config.vanixiets.secrets.${omnigraphTokenGenerator settings.person}.files.token.path;
              };
          };
      };

      roles.client = {
        description = "Delivers the person's token to their account on the host";
        inherit interface;
        perInstance =
          { settings, ... }:
          {
            nixosModule = clientModule nixosModules.secrets settings.person;
            darwinModule = clientModule darwinModules.secrets settings.person;
          };
      };
    };
}
