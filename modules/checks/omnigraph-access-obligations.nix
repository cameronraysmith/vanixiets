# checks.x86_64-linux.omnigraph-access-obligations: the judge of
# flake.lib.omnigraphAccess accepts a server, two clients (one attaching the
# person by account) and a host without the token, and finds exactly one
# problem in each mutant: a token no attachment of the person owns, an owning
# home reading the secure store, an owning home without omnigraph, and a
# server actor reading another file. The fixtures are literals, so the check
# runs on x86_64-linux only; hosts are judged in modules/checks/machines.nix.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      person = "cameron";
      server = "srv";
      generator = self.lib.omnigraphTokenGenerator person;
      path = "/run/secrets/vars/shared/${generator}/token";

      host =
        {
          account ? person,
          owner ? account,
          enable ? true,
          source ? {
            file = path;
          },
          actorFile ? path,
        }:
        {
          vanixiets.secrets.${generator} = {
            files.token.path = path;
            resolved.files.token.owner = owner;
          };
          home-manager-integration.attachments.${account} = { };
          home-manager.users.${account}.programs.omnigraph = {
            inherit enable;
            settings.targets.${server}.auth = {
              provider = "token";
              inherit source;
            };
          };
          services.omnigraph.extraBearerTokenFiles = lib.optionalAttrs (actorFile != null) {
            ${person} = actorFile;
          };
        };

      cases = {
        server = {
          name = server;
          hostConfig = host { };
          problems = 0;
        };
        client = {
          name = "c";
          hostConfig = host { actorFile = null; };
          problems = 0;
        };
        clientByAlias = {
          name = "c";
          hostConfig = host {
            account = self.lib.accountOf person;
            actorFile = null;
          };
          problems = 0;
        };
        noToken = {
          name = "c";
          hostConfig = {
            vanixiets.secrets = { };
            home-manager-integration.attachments.${person} = { };
          };
          problems = 0;
        };
        ownerNotAttachment = {
          name = "c";
          hostConfig = host {
            owner = "root";
            actorFile = null;
          };
          problems = 1;
        };
        homeReadsStore = {
          name = "c";
          hostConfig = host {
            source = {
              store = { };
            };
            actorFile = null;
          };
          problems = 1;
        };
        homeWithoutOmnigraph = {
          name = "c";
          hostConfig = host {
            enable = false;
            actorFile = null;
          };
          problems = 1;
        };
        actorElsewhere = {
          name = server;
          hostConfig = host { actorFile = "/run/elsewhere"; };
          problems = 1;
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        # nixbot: 0 runs, too few to class
        omnigraph-access-obligations = {
          class = "medium";
          measured = false;
        };
      };
      checks.omnigraph-access-obligations = self.lib.mkJudgeCheck pkgs {
        name = "omnigraph-access-obligations";
        judge =
          case:
          self.lib.omnigraphAccess.instanceFailures {
            instanceName = "fixture";
            inherit person server;
            inherit (case) name hostConfig;
          };
        inherit cases;
      };
    };
}
