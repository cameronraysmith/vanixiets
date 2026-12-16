# Remote nix builders as one fleet capability, over nix-grpc-store.
#
# roles.builder runs nix-grpc-daemon on port 50051 in front of the local
# nix-daemon, requiring mutual TLS against the instance CA and granting the
# `trusted` role only to certificates whose CN names a dispatcher. trustClients
# makes the proxy user a Nix trusted user, store-root-equivalent on the builder;
# an untrusted user cannot receive unsigned paths the caller evaluated itself.
# `exclude` decides where a dispatcher sends work, not who is authorized.
#
# The port is reachable only over the mesh. NixOS opens it on the mesh interfaces and binds the
# wildcard through socket activation. nix-darwin has no per-interface firewall,
# so darwin builders bind their ZeroTier address and KeepAlive retries until that
# address exists after boot; launchd has no socket activation, so idleTimeout is
# null there. The upstream darwin module starts the daemon by its store path,
# which launchd can try before the store volume is mounted and then never
# retries, so the arguments are restated behind /bin/wait4path. launchd has no
# ordering between jobs either, so at boot the daemon can also start before
# sops-install-secrets has written its key; the same start polls, bounded, for
# every argument that is one of the machine's sops secrets or templates
# (flake.lib.launchdSecretPoll, which says why not wait4path).
#
# Identities are entries of `vanixiets.secrets`: one shared CA whose private
# key is never deployed, and one certificate per machine with the machine name
# as CN and both serverAuth and clientAuth, so a builder presents it as server
# and a dispatcher as client.
# Builder certificates carry the builder's ZeroTier address and its mesh
# address from the registry as IP SANs, because dispatchers connect to a
# literal address rather than through DNS, and name the machine under both
# `.zt` and the fleet domain.
#
# Nix names a per-builder lock file after the whole store URI, which overflows
# NAME_MAX once the URI spells out store paths, so the URI carries only
# `ca-cert`; putting the instance CA in the system bundle instead would make
# every TLS client on the host trust it. The client certificate and key resolve
# from the plugin's default directory, /run/nix-grpc-store, as symlinks that
# survive secret regeneration. NixOS creates them with tmpfiles; darwin empties
# /run at boot and reruns no activation script, so a RunAtLoad daemon does.
#
# An unreachable builder costs connection retries, after which nix marks it
# disabled for the rest of the hook's lifetime and falls back to a local build;
# work only that builder could take fails with `missing system features`.
{ inputs, config, ... }:
let
  inherit (config.flake.lib) hosts meshInterfaces launchdSecretPoll;
  secretsModules = {
    nixos = config.flake.modules.nixos.secrets;
    darwin = config.flake.modules.darwin.secrets;
  };
  buildBoundModules = {
    nixos = config.flake.modules.nixos.nix-build-bound;
    darwin = config.flake.modules.darwin.nix-build-bound;
  };
  sandboxReaper = config.flake.modules.nixos.nix-sandbox-reaper;
in
{
  flake.clan.modules.nix-builders =
    { lib, ... }:
    let
      port = 50051;
      clientDir = "/run/nix-grpc-store";

      # The plugin's default client file names, mapped to this machine's secrets.
      clientFiles = vars: {
        "ca.crt" = vars.nix-grpc-ca.files."ca.crt".path;
        "client.crt" = vars.nix-grpc-cert.files."cert.pem".path;
        "client.key" = vars.nix-grpc-cert.files."key.pem".path;
      };

      # Symlinks keep each target's owner and mode: the key stays 0400, owned
      # by root, or by nix-grpc-daemon on a machine that also builds, and root
      # reads it either way.
      clientIdentityNixos =
        { config, ... }:
        {
          systemd.tmpfiles.rules = [
            "d ${clientDir} 0755 root root - -"
          ]
          ++ lib.mapAttrsToList (name: target: "L+ ${clientDir}/${name} - - - - ${target}") (
            clientFiles config.vanixiets.secrets
          );
        };

      # The links' targets are in the plist, so a changed target reloads the
      # daemon and RunAtLoad recreates them on activation as well as at boot.
      clientIdentityDarwin =
        { config, ... }:
        {
          launchd.daemons.nix-grpc-client-identity = {
            script = ''
              install -d -m 0755 -o root -g wheel ${clientDir}
            ''
            + lib.concatStrings (
              lib.mapAttrsToList (name: target: ''
                ln -sfn ${target} ${clientDir}/${name}
              '') (clientFiles config.vanixiets.secrets)
            );
            serviceConfig.RunAtLoad = true;
          };
        };

      # The CA and this machine's certificate, defined once per machine whatever
      # its roles, so a machine that both builds and dispatches has one identity.
      identityModule =
        { machine, instances }:
        { pkgs, ... }:
        let
          builderAddresses = lib.unique (
            lib.concatMap (
              instance:
              lib.optional (
                instance.roles ? builder && instance.roles.builder.machines ? ${machine.name}
              ) instance.roles.builder.machines.${machine.name}.settings.address
            ) (lib.attrValues instances)
          );
          host = hosts.${machine.name};
          subjectAltNames = [
            "DNS:${machine.name}.zt"
            "DNS:${host.fqdn}"
          ]
          # A builder's ZeroTier address stays first until ZeroTier's
          # retirement, so the SAN string, which is the generator's validation,
          # does not change when the builder addresses move to the mesh.
          ++ map (address: "IP:${address}") (
            lib.optionals (builderAddresses != [ ]) (
              lib.unique ([ host.zerotier.address ] ++ builderAddresses ++ [ host.address ])
            )
          );
        in
        {
          vanixiets.secrets = {
            # Shared: every machine of the instance trusts the same CA. The
            # private key stays in the repository's encrypted vars and signs
            # machine certificates at generation time only.
            nix-grpc-ca = {
              share = true;
              files."ca.key".deploy = false;
              files."ca.crt".secret = false;
              runtimeInputs = [ pkgs.openssl ];
              script = ''
                openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$out"/ca.key
                openssl req -x509 -new -key "$out"/ca.key -sha256 -days 3650 \
                  -subj "/CN=nix-builders CA" \
                  -addext "basicConstraints=critical,CA:TRUE" \
                  -addext "keyUsage=critical,keyCertSign,cRLSign" \
                  -addext "subjectKeyIdentifier=hash" \
                  -out "$out"/ca.crt
              '';
            };

            # The builder's daemon runs as nix-grpc-daemon and reads the key
            # itself; a dispatcher's build hook runs as root inside nix-daemon.
            # validation regenerates the certificate when its SANs change.
            nix-grpc-cert = {
              dependencies = [ "nix-grpc-ca" ];
              files."key.pem" = lib.optionalAttrs (builderAddresses != [ ]) { owner = "nix-grpc-daemon"; };
              files."cert.pem".secret = false;
              # clan's validation accepts scalars, so the SAN list is joined into
              # the same string the certificate extension uses.
              validation.subjectAltNames = lib.concatStringsSep "," subjectAltNames;
              runtimeInputs = [ pkgs.openssl ];
              script = ''
                openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$out"/key.pem
                openssl req -new -key "$out"/key.pem -subj "/CN=${machine.name}" -out cert.csr
                cat > cert.ext <<'EOF'
                basicConstraints=critical,CA:FALSE
                keyUsage=critical,digitalSignature
                extendedKeyUsage=serverAuth,clientAuth
                subjectAltName=${lib.concatStringsSep "," subjectAltNames}
                EOF
                openssl x509 -req -in cert.csr \
                  -CA "$in"/nix-grpc-ca/ca.crt -CAkey "$in"/nix-grpc-ca/ca.key \
                  -set_serial "0x$(openssl rand -hex 16)" \
                  -sha256 -days 3650 -extfile cert.ext \
                  -out "$out"/cert.pem
              '';
            };
          };
        };

      # Shared by both classes; listen address and activation differ per class.
      mkBuilderModule =
        { roles, machine }:
        { config, ... }:
        let
          vars = config.vanixiets.secrets;
        in
        {
          services.nix-grpc-daemon = {
            enable = true;
            # Remote builds import unsigned store paths from the dispatcher.
            trustClients = true;
            tls = {
              certFile = vars.nix-grpc-cert.files."cert.pem".path;
              keyFile = vars.nix-grpc-cert.files."key.pem".path;
              clientCaFile = vars.nix-grpc-ca.files."ca.crt".path;
            };
            # First match wins and a certificate matching no rule is denied,
            # so a builder that does not dispatch cannot use its peers.
            accessRules = map (dispatcher: {
              cn = dispatcher;
              role = "trusted";
            }) (lib.filter (d: d != machine.name) (lib.attrNames roles.dispatcher.machines));
          };
        };

      # The build bound from the builder's entry and the host registry's
      # thread count, for a builder whose entry sets its slots.
      buildBound =
        class: settings: machine:
        lib.optional (settings.slots != null) {
          imports = [ buildBoundModules.${class} ];
          services.nixBuildBound = {
            inherit (settings) slots cores threadDemandPercent;
            inherit (hosts.${machine.name}) threads;
            dispatchedJobs = settings.maxJobs;
          };
        };

      builderInterface = {
        options = {
          systems = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            description = "Systems this builder builds for.";
          };
          supportedFeatures = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "System features advertised to the scheduler; only claims the host can honour.";
          };
          mandatoryFeatures = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Features a derivation must require to be dispatched here.";
          };
          maxJobs = lib.mkOption {
            type = lib.types.ints.positive;
            default = 1;
            description = "Concurrent jobs a dispatcher sends to this builder.";
          };
          slots = lib.mkOption {
            type = lib.types.nullOr lib.types.ints.positive;
            default = null;
            description = "Builds the host runs at once, dispatched or its own (services.nixBuildBound.slots); null leaves its nix settings alone.";
          };
          cores = lib.mkOption {
            type = lib.types.nullOr lib.types.ints.positive;
            default = null;
            description = "Threads each build is told it may use (services.nixBuildBound.cores); set with slots.";
          };
          threadDemandPercent = lib.mkOption {
            type = lib.types.ints.positive;
            default = 100;
            description = "How large slots x cores may be, in percent of the host's threads (services.nixBuildBound.threadDemandPercent).";
          };
          speedFactor = lib.mkOption {
            type = lib.types.ints.positive;
            default = 1;
            description = "Scheduler weight, compared among builders of the same system.";
          };
          address = lib.mkOption {
            type = lib.types.str;
            description = ''
              The builder's ZeroTier IPv6, read from the registry (flake.lib.hosts).
              Dispatchers connect to it directly and the builder's certificate names it.
            '';
          };
          daemonProcessType = lib.mkOption {
            type = lib.types.nullOr (
              lib.types.enum [
                "Background"
                "Standard"
                "Adaptive"
                "Interactive"
              ]
            );
            default = null;
            description = "darwin: nix.daemonProcessType when non-null. Host-wide: it also governs the owner's local builds.";
          };
          daemonIOLowPriority = lib.mkOption {
            type = lib.types.nullOr lib.types.bool;
            default = null;
            description = "darwin: nix.daemonIOLowPriority when non-null. Host-wide.";
          };
        };
      };

      dispatcherInterface = {
        options = {
          buildersUseSubstitutes = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = "Let builders substitute dependencies from their caches instead of receiving them from this machine.";
          };
          exclude = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Builders this machine does not dispatch to.";
          };
        };
      };

      mkDispatcher =
        {
          roles,
          settings,
          machine,
        }:
        let
          builders = lib.filterAttrs (
            name: _: name != machine.name && !(lib.elem name settings.exclude)
          ) roles.builder.machines;
          # The client certificate and key resolve by default; the CA does
          # not, because the plugin's default is the system bundle.
          # connect-timeout stays well below the plugin's 30s default: laptops
          # in this fleet are routinely asleep, and a build must not stall half
          # a minute per unreachable builder before nix disables it.
          storeUri =
            builder:
            "grpc://[${builder.settings.address}]:${toString port}?ca-cert=${clientDir}/ca.crt&connect-timeout=5";
        in
        { config, pkgs, ... }:
        let
          client = config.programs.nix-grpc-store;
          # clan-cli runs its own nix, which loads the system nix.conf and so
          # this plugin; the loader finds no build for that nix unless the
          # dispatcher carries one built against it.
          clanNix = pkgs.clan-cli.runtimeDependenciesMap.nix;
        in
        {
          # The flake exports the client only under nixosModules; it sets
          # nix.settings alone, which nix-darwin provides too.
          imports = [ inputs.nix-grpc-store.nixosModules.client ];

          programs.nix-grpc-store.enable = true;
          programs.nix-grpc-store.package = client.packageSet.plugin-dispatcher.overrideAttrs (old: {
            paths = old.paths ++ [ (client.packageSet.pluginFor clanNix) ];
          });

          nix.buildMachines = lib.mapAttrsToList (_: builder: {
            hostName = storeUri builder;
            protocol = null;
            inherit (builder.settings)
              systems
              maxJobs
              speedFactor
              supportedFeatures
              mandatoryFeatures
              ;
          }) builders;

          nix.distributedBuilds = true;
          nix.settings.builders-use-substitutes = lib.mkIf settings.buildersUseSubstitutes true;
        };
    in
    {
      _class = "clan.service";
      manifest = {
        name = "nix-builders";
        description = "Remote nix builders and the machines that dispatch to them";
        categories = [ "System" ];
        readme = ''
          Remote nix build capability across the fleet over nix-grpc-store.
          `builder` machines run nix-grpc-daemon on port 50051, reachable
          over ZeroTier only, and grant the `trusted` role to every
          dispatcher of the instance by mTLS certificate CN; `dispatcher`
          machines load the grpc:// store plugin and add a nix.buildMachines
          entry for every builder they do not exclude.
        '';
      };

      # The client identity is per machine, like the vars it links, so a
      # machine dispatching in several instances links it once.
      perMachine =
        { machine, instances, ... }:
        let
          dispatches = lib.elem "dispatcher" machine.roles;
        in
        {
          nixosModule = {
            imports = [
              secretsModules.nixos
              (identityModule { inherit machine instances; })
            ]
            ++ lib.optional dispatches clientIdentityNixos;
          };
          darwinModule = {
            imports = [
              secretsModules.darwin
              (identityModule { inherit machine instances; })
            ]
            ++ lib.optional dispatches clientIdentityDarwin;
          };
        };

      roles.builder = {
        description = "Serves remote builds to the instance's dispatchers";
        interface = builderInterface;
        perInstance =
          {
            roles,
            settings,
            machine,
            ...
          }:
          {
            nixosModule =
              { config, ... }:
              {
                imports = [
                  inputs.nix-grpc-store.nixosModules.server
                  secretsModules.nixos
                  (mkBuilderModule { inherit roles machine; })
                  sandboxReaper
                ]
                ++ buildBound "nixos" settings machine;
                # Socket activation binds the wildcard at boot, before the mesh
                # is up; the firewall keeps the port off every other interface.
                services.nix-grpc-daemon = {
                  listen = "[::]:${toString port}";
                  # Loopback only; the host's fleet collector scrapes it. The
                  # daemon exits after its idle timeout, so the endpoint is up
                  # only around builds (flake.lib.otelEnvelopeTargets).
                  metricsListen = "127.0.0.1:9464";
                };
                networking.firewall.interfaces = lib.genAttrs (meshInterfaces config) (_: {
                  allowedTCPPorts = [ port ];
                });
              };

            darwinModule =
              { config, pkgs, ... }:
              {
                imports = [
                  inputs.nix-grpc-store.darwinModules.default
                  secretsModules.darwin
                  (mkBuilderModule { inherit roles machine; })
                ]
                ++ buildBound "darwin" settings machine;
                services.nix-grpc-daemon = {
                  listen = "[${settings.address}]:${toString port}";
                  # The upstream darwin module asserts this: launchd provides
                  # no socket activation to restart an idle-exited daemon.
                  idleTimeout = null;
                  # nix-grpc-store's Seatbelt profile (474723d) is applied
                  # before the listening port is added and allows binding only
                  # the listening ports, never port 0, so gRPC's IPv6 probe (a
                  # bind to [::1]:0) fails and gRPC treats IPv6, the only kind
                  # of address a darwin builder listens on (its mesh address),
                  # as unsupported: with --sandbox the daemon exits with
                  # "Address family not supported by protocol family" on [::1]
                  # as on the mesh address, and binds without it.
                  sandbox.enable = false;
                  # Loopback only; the host's fleet collector scrapes it
                  # (flake.lib.otelCollectorDarwin's nixGrpcDaemonMetrics).
                  metricsListen = "127.0.0.1:9464";
                };
                # stderr reaches the unified log through /usr/bin/logger (`log
                # show --predicate 'process == "logger" AND userID == 450'`;
                # logger's -t tag is dropped there). Upstream's StandardErrorPath
                # file is rotated by newsyslog without a pid file, and the daemon
                # cannot reopen descriptors launchd opened, so after one rotation
                # it wrote to an unlinked inode. A fifo, not a pipeline, keeps
                # the daemon the job's process, so launchd's SIGTERM reaches its
                # drain of in-flight builds. Should logger die, the daemon
                # ignores SIGPIPE and runs on unlogged until restarted. The file
                # keeps the shell's own errors.
                launchd.daemons.nix-grpc-daemon.serviceConfig.ProgramArguments =
                  let
                    args = map toString (
                      import "${inputs.nix-grpc-store}/nixos/daemon-args.nix" {
                        cfg = config.services.nix-grpc-daemon;
                        inherit lib pkgs;
                      }
                    );
                    fifo = "${dirOf config.launchd.daemons.nix-grpc-daemon.serviceConfig.StandardErrorPath}/stdio.fifo";
                  in
                  lib.mkForce (
                    [
                      "/bin/sh"
                      "-c"
                      (
                        "/bin/wait4path /nix/store && "
                        + launchdSecretPoll.prefix { } (launchdSecretPoll.namedIn config (lib.concatStringsSep " " args))
                        + "f=${fifo}; rm -f \"$f\"; mkfifo -m 0600 \"$f\"; "
                        + ''/usr/bin/logger <"$f" & exec "$@" >"$f" 2>&1''
                      )
                      "sh"
                    ]
                    ++ args
                  );

                nix.daemonProcessType = lib.mkIf (settings.daemonProcessType != null) settings.daemonProcessType;
                nix.daemonIOLowPriority = lib.mkIf (
                  settings.daemonIOLowPriority != null
                ) settings.daemonIOLowPriority;
              };
          };
      };

      roles.dispatcher = {
        description = "Dispatches builds to the instance's builders";
        interface = dispatcherInterface;
        perInstance =
          {
            roles,
            settings,
            machine,
            ...
          }:
          {
            nixosModule = mkDispatcher { inherit roles settings machine; };
            darwinModule = mkDispatcher { inherit roles settings machine; };
          };
      };
    };

  flake.secretRotation.secrets = {
    "vars:nix-grpc-ca" = {
      origin = "generated";
      place = "clan";
      procedure = "ca-overlap";
      class = "ca-key";
    };
    "vars:nix-grpc-cert" = {
      origin = "generated";
      place = "clan";
      procedure = "regenerate";
      class = "leaf-cert";
    };
  };
}
