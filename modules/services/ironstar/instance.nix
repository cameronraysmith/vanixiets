# One ironstar as typed options, and what follows from them as values, with
# nothing of the place it runs in: ./nixos.nix renders it for a NixOS host. The
# design, with the reasons, is openspec/changes/add-ironstar-service/design.md.
_:
let
  module =
    { config, lib, ... }:
    let
      inherit (lib) mkOption types;
      value =
        type: description: value:
        mkOption {
          inherit type description;
          readOnly = true;
          default = value;
          defaultText = lib.literalMD "computed from the other options";
        };

      # Without sign-in ironstar answers only its own machine and treats whoever
      # asks as one person, so the name stands here: reachable by others and
      # without sign-in has no spelling.
      signInOptions.options = {
        domain = mkOption {
          type = types.strMatching "[a-z0-9-]+(\\.[a-z0-9-]+)+";
          description = "The name under which browsers find it, over https at the usual port.";
          example = "ironstar.example.org";
        };
        issuer = mkOption {
          type = types.strMatching "https://[^[:space:]?#]+";
          description = "The OpenID Connect server exactly as it calls itself. Rauthy's ends with a slash; ironstar notices a difference only when somebody signs in.";
          example = "https://auth.example.org/auth/v1/";
        };
        client = mkOption {
          type = types.strMatching "[a-zA-Z0-9_-]{2,}";
          default = "ironstar";
          description = "ironstar's client id at that server, which people see when they sign in. Two instances on a host cannot share one.";
        };
        admin = mkOption {
          type = types.nullOr (types.strMatching "[^[:space:]]+");
          default = null;
          description = "Id at that server, its `sub`, of the account that may always use ironstar and gives others their rights. The id exists only once the account does; until it stands here nobody can give a right.";
        };
        accountPage = mkOption {
          type = types.nullOr (types.strMatching "https://[^[:space:]]+");
          default = null;
          description = "Where people manage their accounts at that server. ironstar's account menu links it; without it the entry is missing. A version that does not know the setting ignores it.";
          example = "https://auth.example.org/auth/v1/account";
        };
      };

      signsIn = config.signIn != null;
      address = "https://${config.signIn.domain}";
      requestSeconds = 30;

      render =
        place:
        let
          database = "${place.stateDirectory}/ironstar.db";
        in
        {
          inherit database;
          # Without sign-in the program starts only when it is told so.
          arguments = lib.optional (!signsIn) "--local";
          environment = {
            IRONSTAR_HOST = place.address;
            IRONSTAR_PORT = toString place.port;
            IRONSTAR_DATABASE = database;
            IRONSTAR_DATA_DIR = place.tablesDirectory;
            # Open pages learn of what is new through it, within the process.
            IRONSTAR_ENABLE_ZENOH = "true";
            IRONSTAR_SHUTDOWN_TIMEOUT_SECS = toString requestSeconds;
            RUST_LOG = config.logFilter;
          }
          // lib.optionalAttrs config.bundledDatasets {
            IRONSTAR_BUNDLED_DATASETS = "true";
          }
          // lib.optionalAttrs config.madeUpData {
            IRONSTAR_NOTICE = "This is the staging copy, with invented data. What is entered here can be deleted at any time.";
          }
          // lib.optionalAttrs (config.programs != { }) {
            IRONSTAR_PROGRAMS = place.programsDirectory;
          }
          // lib.optionalAttrs (config.collector != null) {
            OTEL_EXPORTER_OTLP_ENDPOINT = config.collector;
            OTEL_SERVICE_NAME = "ironstar";
          }
          // lib.optionalAttrs signsIn (
            {
              IRONSTAR_ADDRESS = address;
              IRONSTAR_SIGN_IN_SERVER = config.signIn.issuer;
              IRONSTAR_SIGN_IN_CLIENT = config.signIn.client;
              IRONSTAR_SIGN_IN_SECRET_FILE = "${place.secretsDirectory}/client";
            }
            // lib.optionalAttrs (config.signIn.admin != null) {
              IRONSTAR_SIGN_IN_ADMIN = config.signIn.admin;
            }
            // lib.optionalAttrs (config.signIn.accountPage != null) {
              IRONSTAR_SIGN_IN_ACCOUNT_PAGE = config.signIn.accountPage;
            }
          );
        };
    in
    {
      options = {
        package = mkOption {
          type = types.nullOr types.package;
          default = null;
          description = "The ironstar package. Null if the module that runs the instance determines the program itself.";
        };
        programs = mkOption {
          type = types.addCheck (types.attrsOf types.package) (
            programs: lib.all (name: builtins.match "[a-z0-9_-]{1,64}" name != null) (lib.attrNames programs)
          );
          default = { };
          example = lib.literalExpression "{ row-counter = pkgs.row-counter; }";
          description = "The analysis programs by the names under which people choose them: lower-case letters, digits, `-` and `_`, at most 64. Each reads one table from its standard input and writes one to its standard output. ironstar starts it as its child, with the server's user and an empty environment, and everybody who may use ironstar can run each of them on every dataset. Without one a run can only count rows. A version that does not know the setting ignores it, so there too a run can only count rows.";
        };
        bundledDatasets = mkOption {
          type = types.bool;
          default = true;
          description = "Whether the start brings in the datasets that come with ironstar, which its dashboards show. A version that does not know the setting ignores it. Without `signIn` they are brought in either way.";
        };
        madeUpData = mkOption {
          type = types.bool;
          default = false;
          description = "Whether this is a trial copy, whose data nobody needs. ironstar then says so at the top of every page, and the host's backup may leave the instance out. A version that does not know the setting shows nothing.";
        };
        signIn = mkOption {
          type = types.nullOr (types.submodule signInOptions);
          default = null;
          description = "How people sign in, or null: then only programs on the same machine reach it, and all of them as one person.";
        };
        collector = mkOption {
          type = types.nullOr (types.strMatching "http://[^/[:space:]]+");
          default = null;
          description = "Address of an OpenTelemetry collector that takes ironstar's traces and measurements over HTTP. Null sends nothing. ironstar sends without encryption, so the collector belongs on the same machine. A collector that does not know ironstar may drop what it gets without a word.";
        };
        logFilter = mkOption {
          type = types.str;
          default = "info";
          description = "What it logs, and which of its own spans it sends, in the form of `RUST_LOG`.";
        };

        render = value (types.functionTo types.raw) ''
          Function from the runtime settings of a host, `{ name, address, port, stateDirectory,
          tablesDirectory, programsDirectory, secretsDirectory }`, to the `arguments` and the
          `environment` of the program and the path of its `database`. `address`
          is an IPv4 address, and without `signIn` the program refuses one that
          other machines reach. It writes to `stateDirectory` and to
          `tablesDirectory`, which has to exist. `programsDirectory` holds an
          executable for each of `programs` under its name, and nobody else may
          write to it: what lies there runs as the server. `secretsDirectory` holds the
          files named in `secrets`, read once at the start.
        '' render;
        health =
          value types.str "Path that answers 200 once it serves, under any host name."
            "/health/ready";
        stopSeconds =
          value types.ints.positive
            "Seconds from SIGTERM until it has ended by itself: streams of open pages end at once, other open requests get ${toString requestSeconds}, the last telemetry 6."
            (requestSeconds + 10);
        memoryMiB =
          value types.ints.positive
            "Memory it needs: queries share 1024 MiB, which a single function call on a large value can exceed. The rest was chosen for two workers at a time, and up to five compute at once; an instance with `programs` may need more."
            2048;
        secrets =
          value (types.attrsOf types.raw)
            "The secrets by file name, each with its purpose. The sign-in server makes them."
            (
              lib.optionalAttrs signsIn {
                client.purpose = "Client secret with which ironstar authenticates to ${config.signIn.issuer} as the client ${config.signIn.client}.";
              }
            );
        registration =
          value (types.nullOr types.raw)
            "What the sign-in server must know of this client, in the format of Rauthy's `clients.json`; null without `signIn`. Where `vanixiets.rauthy` has the server, assign it there as `clients.<client>`."
            (
              if !signsIn then
                null
              else
                {
                  name = if config.madeUpData then "ironstar (staging)" else "ironstar";
                  client_uri = address;
                  confidential = true;
                  redirect_uris = [ "${address}/callback" ];
                  backchannel_logout_uri = "${address}/sign-out/server";
                  flows_enabled = [ "authorization_code" ];
                  challenges = [ "S256" ];
                  # ironstar shows everybody their own name and email address.
                  scopes = [
                    "openid"
                    "profile"
                    "email"
                  ];
                  # ironstar takes `mfa` in a token for a passkey, which holds
                  # only while the server admits no account without one.
                  force_mfa = true;
                }
            );
      };
    };
in
{
  flake.modules.service.ironstar = module;
}
