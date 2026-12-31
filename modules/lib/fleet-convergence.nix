# flake.lib.fleetConvergence: which hosts converge to the vetted `deploy`
# branch by pulling it with comin, and the judge of each host's convergence
# settings.
#
# `hosts` is the whole plan; `enrolled` is how far it has gone.
# A host joins `enrolled` in the commit that enables comin on it, so every
# machine check stays green before and after. `observeOnly` hosts run comin
# with the gate refusing everything.
#
# The judge runs on every machine check and judges:
# - the comin settings, only on enrolled hosts;
# - comin's absence, on every other host;
# - on every host in `hosts`, that no secret file is needed for activation,
#   since neither a convergence nor the fleet deployer sends one.
#
# `problems` judges the plan's own data and is asserted empty by
# modules/checks/machines.nix.
{
  config,
  lib,
  withSystem,
  ...
}:
let
  inherit (config.flake.lib)
    fleetDeployer
    machineSystems
    mesh
    vars
    ;
  inventory = config.flake.clan.inventory.machines;

  # The fleet deployer leaves out stibnite, from which people deploy by hand.
  hosts = lib.sort lib.lessThan (fleetDeployer.targets ++ [ "stibnite" ]);
  enrolled = [
    "pyrite"
    "cinnabar"
    "magnetite"
    "argentum"
    "rosegold"
    "stibnite"
  ];
  observeOnly = lib.subtractLists enrolled hosts;
  # The account whose steering keys, each held by a security key, sign a
  # release.
  operator = "crs58";
  inherit (config.flake.users.${operator}.meta) steeringKeys;
  signers = steeringKeys;

  laptops = lib.filter (name: lib.elem "laptop" config.flake.lib.hosts.${name}.tags) hosts;
  # How long nobody may have used a laptop's console before its gate accepts a
  # release. An activation of a Mac leaves the desktop's programs running, so
  # there only the power counts.
  idleSecondsOf = name: if lib.elem name macs then null else 1800;
  macs = lib.filter (name: config.flake.lib.hosts.${name}.class == "darwin") hosts;
  # The host the build service runs on, whose gate waits for its work.
  buildHost = "magnetite";
  # The units of the build host that a running build or its way in and out
  # goes through: nixbot and its database, the store's daemon, the cache, the
  # merge queue, and the name service, firewall, mesh and SSH that a fetch or a
  # remote builder's connection needs. A release that touches one of them waits
  # for running builds.
  buildNeeds = [
    "nixbot.service"
    "nixbot.socket"
    "nix-daemon.service"
    "nix-daemon.socket"
    "postgresql.service"
    "niks3.service"
    "nginx.service"
    "gitea-mq.service"
    "dnsmasq.service"
    "firewall.service"
    "tincr-${mesh.instance}.service"
    "sshd.service"
  ];
  # What nixbot's units ask for and `buildNeeds` leaves out, with the reason.
  buildNeedsLeftOut = {
    "postgresql.target" =
      "a switch starts targets and stops none of them; the server behind this one is postgresql.service";
    "network-online.target" = "a switch starts targets and stops none of them";
    "unclean-boot.service" =
      "only a Wants= dependency, so nixbot runs without it, and no switch restarts it";
  };

  # Read back through the flake, so a check can render every reader below with
  # another source, or another time limit.
  inherit (config.flake.lib.fleetConvergence) source nixbotBusyLimit nixbotBusyEnds;
  # How the source's credential is presented: `cominAuth` to comin's remote,
  # `sourceEnvironment` to every git command of this repository's programs.
  # git runs a helper given as `!<command>` in a shell, with the operation as
  # its argument, and asks this one for the source's own origin alone.
  byToken = lib.hasPrefix "http" source.address;
  cominAuth = lib.optionalAttrs (source.credential != null) (
    if byToken then
      { access_token_path = source.credential; }
    else
      { ssh_deploy_key_path = source.credential; }
  );
  sourceEnvironment = lib.optionalAttrs (source.credential != null) (
    if byToken then
      {
        GIT_CONFIG_COUNT = "1";
        GIT_CONFIG_KEY_0 = "credential.${lib.head (builtins.match "(https?://[^/]+).*" source.address)}.helper";
        GIT_CONFIG_VALUE_0 = "!f() { echo username=x-access-token; echo \"password=$(cat ${lib.escapeShellArg source.credential})\"; }; f";
      }
    else
      {
        GIT_SSH_COMMAND = "ssh -i ${lib.escapeShellArg source.credential} -o IdentitiesOnly=yes -o BatchMode=yes";
      }
  );
  # The followed repository's `<owner>/<repository>`, as its forge names it.
  sourceSlug = lib.head (
    builtins.match ".*[/:]([^/:]+/[^/]+)" (lib.removeSuffix ".git" source.address)
  );
  # The repository nixbot builds, which need not be the one the servers follow,
  # and what its flake puts before this flake's check names. The alerts and the
  # dashboards count its builds beside the followed repository's
  # (flake.lib.nixbotBuilds).
  built = {
    slug = "sciexp/orbifold";
    attrPrefix = "vanixiets-";
  };
  # The repositories nixbot built this flake in before, each a value `built`
  # had. The store keeps builds under the name their repository had, so a
  # change of `built`, or of an address that changes `sourceSlug`, puts the
  # value left behind here for as long as its builds are read, 30 days.
  builtBefore = [
    {
      slug = "cameronraysmith/vanixiets";
      attrPrefix = "";
    }
  ];
  # A path of the flake, from the repository's top.
  inSource =
    path:
    lib.removePrefix "./" (
      lib.path.subpath.join [
        source.directory
        path
      ]
    );
  principal = "release@vanixiets";
  allowedSignersEtc = "comin/allowed-signers";
  allowedSignersLine = key: ''${principal} namespaces="git" ${key}'';
  # The whole allowed-signers file comin and the effects verify against.
  allowedSignersText = lib.concatMapStrings (key: allowedSignersLine key + "\n");
  exporter = {
    address = "127.0.0.1";
    port = 4243;
  };
  # comin's gRPC socket: root's alone, with its group left unchanged.
  grpcSocket = {
    mode = "0700";
    group = "";
  };
  # What comin does with a release: activate it, with no boot entry
  # and no profile, so a host that restarts before the release is confirmed
  # starts the last confirmed system. fleet-converge-health makes a confirmed
  # release the system the host starts from.
  operation = "test";
  gateConfigEtc = "fleet-converge/gate.json";
  healthConfigEtc = "fleet-converge/health.json";
  # The ntfy client, token file and topic of a converging host's posts,
  # which fleet-deploy-watch reads at this path.
  postConfigEtc = "fleet-converge/post.json";
  nixbotMetrics = "http://127.0.0.1:9180/metrics";
  # The ntfy topic every convergence outcome is posted to, with the alerter
  # token: the one the operator's phone follows, the alert evaluator's.
  topic = "fleet-alerts";

  # The branch every converging host follows.
  releaseBranch = "deploy";

  # Judge of the plan's data:
  # - `enrolled` and `observeOnly` within `hosts`;
  # - `signers` exactly `steeringKeys`, so a signer is declared nowhere else;
  # - the credential of `source` presented to https:// or SSH alone.
  planProblems =
    {
      hosts,
      enrolled,
      observeOnly,
      signers,
      steeringKeys,
      source,
    }:
    let
      outside =
        what: names:
        map (name: "${name} is ${what} but not a converging host") (lib.subtractLists hosts names);
    in
    outside "enrolled" enrolled
    ++ outside "observe-only" observeOnly
    ++
      lib.optional (signers != steeringKeys)
        "flake.lib.fleetConvergence.signers is not ${operator}'s meta.steeringKeys, the one place a release signer is declared"
    ++ lib.optional (
      source.credential != null
      && builtins.match "https://.+|ssh://.+|[^/:]+@[^/:]+:.+" source.address == null
    ) "the source's credential would go to ${source.address}, which is neither https:// nor SSH";

  # `key = value` lines of a NIX_CONFIG, as an attribute set of strings.
  parseNixConfig =
    text:
    lib.listToAttrs (
      lib.concatMap (
        line:
        let
          m = builtins.match "[[:space:]]*([^=[:space:]]+)[[:space:]]*=[[:space:]]*(.*[^[:space:]])?[[:space:]]*" line;
        in
        lib.optional (m != null) (
          lib.nameValuePair (lib.elemAt m 0) (if lib.elemAt m 1 == null then "" else lib.elemAt m 1)
        )
      ) (lib.splitString "\n" text)
    );

  # comin's unit on NixOS carries, as the one variable of
  # serviceConfig.Environment, cominUnitVariable, the identity of
  # everything else in it, by which fleet-converge-signers sees that the
  # running comin was started from another one. So does its job on darwin,
  # among its EnvironmentVariables.
  cominUnitVariable = "FLEET_CONVERGE_COMIN_UNIT";
  cominUnitIdentity =
    unit:
    builtins.hashString "sha256" (
      builtins.toJSON {
        inherit (unit) environment;
        serviceConfig = removeAttrs unit.serviceConfig [ "Environment" ];
      }
    );
  # The job's environment is an argument of its own, since the job cannot name
  # what is computed from its merged value.
  cominJobIdentity =
    job: environment:
    builtins.hashString "sha256" (
      builtins.toJSON {
        environment = removeAttrs environment [ cominUnitVariable ];
        serviceConfig = removeAttrs job.serviceConfig [ "EnvironmentVariables" ];
      }
    );

  # Per-host judge over `facts`:
  #     class                 "nixos" or "darwin"
  #     configurationRevision system.configurationRevision
  #     comin                 null when comin is not enabled, else
  #       remotes             [ { url; credentials; branch; operation; testing; } ], credentials the paths its `auth` names
  #       directory           repositorySubdir
  #       confirmer           deployConfirmer.mode
  #       exporter            { address; port; }
  #       grpcSocket          { mode; group; } of comin's gRPC socket
  #       gpgKeys             gpgPublicKeyPaths
  #       allowedSignersPath  sshAllowedSignersPath
  #       allowedSignersFile  the store path of the file under /etc/${allowedSignersEtc}, or null
  #       allowedSigners      that file's lines, or null
  #       signersRestart      the command line of the unit or job that restarts comin for what changed, as a list, or null
  #       unitIdentity        { computed; named; }: the identity of comin's unit or job and the one in its environment
  #       postBuild           postBuildCommand, as a string, or null
  #       postDeployment      postDeploymentCommand, as a string, or null
  #       nixConfig           NIX_CONFIG of comin's process, parsed
  #       nix                 "locked" (nix-eval-locked), "awake" (flake.lib.nixAwake) or another name: the `nix` comin runs first
  #       memoryMax           MemoryMax of comin's unit, or null (NixOS)
  #       evalLock            whether the host evaluation lock is enabled (NixOS)
  #       gateScheduled       whether the gate's timer or launchd job is declared
  #       gateFindsWatcher    whether the PATH of the gate's own unit or job has the host's fleet-deploy-watch
  #       watcher             the rollback watcher's launchd job ({ domain; job; }), or null (darwin)
  #       watcherEtc          the texts of the files under /etc that name that job, null for one that is not installed (darwin)
  #     activationFiles       the committed paths of the secret files its generators need for activation, for a host in `hosts`, else [ ]
  #
  # `gateWaits` are the `waiting` values the host's gate accepts in the deploy
  # record. A gate that does not know one reads a record that holds it as
  # unreadable and refuses every release.
  hostProblems =
    {
      name,
      facts,
      isEnrolled,
      signers,
      gate,
      health,
      signersRestart,
      isObserveOnly,
      gateWaits,
    }:
    let
      c = facts.comin;
      nixos = facts.class == "nixos";
      software = lib.filter (key: !lib.hasPrefix "sk-ssh-ed25519@openssh.com " key) signers;
      cominProblems =
        lib.optional (
          facts.configurationRevision != null
        ) "${name} sets system.configurationRevision, so its closure depends on the commit hash"
        ++ (
          if lib.length c.remotes != 1 then
            [ "${name}'s comin has ${toString (lib.length c.remotes)} remotes, not one" ]
          else
            let
              r = lib.head c.remotes;
            in
            lib.optional (r.url != source.address) "${name}'s comin remote is ${r.url}, not ${source.address}"
            ++ map (path: "${name}'s comin remote carries the credential ${path}, which is not the source's") (
              lib.remove source.credential r.credentials
            )
            ++ lib.optional (
              source.credential != null && !lib.elem source.credential r.credentials
            ) "${name}'s comin remote lacks the source's credential ${source.credential}"
            ++ lib.optional (
              r.branch != releaseBranch
            ) "${name}'s comin follows ${r.branch}, not ${releaseBranch}"
            ++
              lib.optional (r.operation != operation)
                "${name}'s comin deploys ${r.branch} with the operation ${r.operation}, not ${operation}, so a release would become the boot default before it is confirmed"
            ++
              lib.optional (r.testing != "")
                "${name}'s comin follows the testing branch ${r.testing}, whose signed head it would deploy ahead of ${releaseBranch}"
        )
        ++ lib.optional (
          c.directory != source.directory
        ) "${name}'s comin evaluates the repository's directory ${c.directory}, not ${source.directory}"
        ++ lib.optional (
          c.confirmer != "manual"
        ) "${name}'s comin deploy confirmer is ${c.confirmer}, not manual"
        ++
          lib.optional (c.exporter != exporter)
            "${name}'s comin exporter listens on ${c.exporter.address}:${toString c.exporter.port}, not ${exporter.address}:${toString exporter.port}"
        ++ lib.optional (c.gpgKeys != [ ]) "${name}'s comin accepts GPG keys"
        ++
          lib.optional (c.grpcSocket != grpcSocket)
            "${name}'s comin gRPC socket has mode ${c.grpcSocket.mode} and group \"${c.grpcSocket.group}\", not mode ${grpcSocket.mode} and group \"${grpcSocket.group}\""
        ++ lib.optional (
          signers == [ ]
        ) "${name} is enrolled but flake.lib.fleetConvergence.signers is empty"
        ++ lib.optional (
          c.allowedSigners != map allowedSignersLine signers
        ) "${name}'s comin allowed signers are not exactly flake.lib.fleetConvergence.signers"
        ++
          lib.optional (software != [ ])
            "${name}'s comin accepts signing keys that are not held by a hardware security key: ${lib.concatStringsSep ", " software}"
        # comin reads the file once, when it starts.
        ++
          lib.optional (c.allowedSignersPath != c.allowedSignersFile)
            "${name}'s comin does not name its allowed-signers file by store path, so a changed list would not change its unit"
        ++
          lib.optional
            (
              c.signersRestart != [
                signersRestart
                c.unitIdentity.computed
              ]
              || c.unitIdentity.named != c.unitIdentity.computed
            )
            "${name} does not run fleet-converge-signers with the identity of its comin configuration, so after a push deploy or a rollback comin would keep its old configuration or list of signers"
        ++ lib.optional (
          c.postBuild != gate
        ) "${name}'s comin post-build command is not fleet-converge-gate"
        ++ lib.optional (
          c.postDeployment != health
        ) "${name}'s comin post-deployment command is not fleet-converge-health"
        ++ lib.optional (
          c.nixConfig.max-jobs or null != "0" || c.nixConfig.builders or null != ""
        ) "${name}'s comin environment does not set max-jobs = 0 and an empty builders"
        ++ lib.optional (
          nixos && c.nixConfig.always-allow-substitutes or null != "true"
        ) "${name}'s comin environment does not set always-allow-substitutes = true"
        ++ lib.optional (
          nixos && c.nix != "locked"
        ) "${name}'s comin runs ${c.nix} first, not nix-eval-locked"
        ++ lib.optional (!nixos && c.nix != "awake") "${name}'s comin runs ${c.nix}, not flake.lib.nixAwake"
        ++ lib.optional (nixos && c.memoryMax == null) "${name}'s comin unit has no MemoryMax"
        ++ lib.optional (nixos && !c.evalLock) "${name} runs comin without the host evaluation lock"
        ++ lib.optional (!c.gateScheduled) "${name} does not schedule fleet-converge-gate"
        ++
          lib.optional (!isObserveOnly && !lib.elem "machine-key" gateWaits)
            "${name}'s fleet-converge-gate does not support the waiting value machine-key, so it would treat a deploy record that contains one as unreadable"
        ++ lib.optionals (!isObserveOnly) armProblems;
      # A gate that cannot start the watcher accepts no release.
      armProblems =
        lib.optional (
          !c.gateFindsWatcher
        ) "${name}'s fleet-converge-gate does not have fleet-deploy-watch in its PATH"
        ++ lib.optionals (!nixos) (
          let
            job = fleetDeployer.watcherProblems name c.watcher;
            wrong = lib.attrNames (
              lib.filterAttrs (file: text: c.watcherEtc.${file} or null != text) (
                fleetDeployer.watcherEtc c.watcher
              )
            );
          in
          if job != [ ] then
            job
          else
            lib.optional (wrong != [ ])
              "${name} does not install its rollback watcher's job for fleet-deploy-watch --arm: ${
                lib.concatMapStringsSep ", " (file: "/etc/${file}") wrong
              }"
        );
    in
    lib.optional (facts.activationFiles != [ ])
      "${name} declares ${lib.concatStringsSep ", " facts.activationFiles} as needed for activation, but neither comin nor the fleet deployer uploads such files: clan does so only at install, in a hand deploy or with `clan vars upload`"
    ++ (
      if isEnrolled then
        if c == null then [ "${name} is enrolled but does not enable comin" ] else cominProblems
      else
        lib.optional (c != null) "${name} enables comin but is not enrolled"
    );

  # The secret files a host's generators need for `activation`. One needed for
  # `partitioning` is used once, at install, and clan refuses to upload it in an
  # update (clan-core clan_lib/vars/secret_modules/sops.py).
  activationFilesFrom =
    name: generators:
    lib.concatLists (
      lib.mapAttrsToList (
        generator: spec:
        map
          (
            file:
            vars.relPath {
              inherit generator file;
              machine = if spec.share then null else name;
            }
          )
          (
            lib.attrNames (lib.filterAttrs (_: file: file.secret && file.neededFor == "activation") spec.files)
          )
      ) generators
    );

  packagesOf = name: withSystem machineSystems.${name} ({ config, ... }: config.packages);

  factsOf =
    name: hostConfig:
    let
      class = inventory.${name}.machineClass;
      nixos = class == "nixos";
      packages = packagesOf name;
      cfg = hostConfig.services.comin;
      enabled = hostConfig.services ? comin && cfg.enable;
      unit = hostConfig.systemd.services.comin;
      daemon = hostConfig.launchd.daemons.comin;
      environment = if nixos then unit.environment else daemon.serviceConfig.EnvironmentVariables or { };
      # A configuration's `config` carries no _module; its nixpkgs.pkgs is
      # the package set it was built with.
      awakeBin = "${config.flake.lib.nixAwake hostConfig.nixpkgs.pkgs}/bin";
      nixOf =
        if nixos then
          let
            first = lib.head (unit.path ++ [ null ]);
          in
          if first == null then
            "nothing"
          else if
            (packages.nix-eval-locked or null) != null && first.outPath == packages.nix-eval-locked.outPath
          then
            "locked"
          else
            first.name or (toString first)
        else
          let
            first = lib.head (lib.splitString ":" (environment.PATH or ""));
          in
          if first == awakeBin then "awake" else first;
      etc = hostConfig.environment.etc.${allowedSignersEtc} or null;
      pathString = p: if p == null then null else toString p;
    in
    {
      inherit class;
      configurationRevision = hostConfig.system.configurationRevision or null;
      comin =
        if !enabled then
          null
        else
          {
            remotes = map (r: {
              inherit (r) url;
              credentials = lib.filter (path: path != null && path != "") [
                (r.auth.access_token_path or null)
                (r.auth.ssh_deploy_key_path or null)
                (r.auth.ssh_agent_sock_path or null)
              ];
              branch = r.branches.main.name;
              inherit (r.branches.main) operation;
              testing = r.branches.testing.name;
            }) cfg.remotes;
            directory = cfg.repositorySubdir;
            confirmer = cfg.deployConfirmer.mode;
            exporter = {
              address = cfg.exporter.listen_address;
              inherit (cfg.exporter) port;
            };
            grpcSocket = {
              mode = cfg.grpc.unix_socket_mode;
              group = cfg.grpc.unix_socket_group;
            };
            gpgKeys = cfg.gpgPublicKeyPaths;
            allowedSignersPath = cfg.sshAllowedSignersPath;
            allowedSignersFile = if etc == null then null else "${etc.source}";
            allowedSigners =
              if etc == null || etc.text or null == null then
                null
              else
                lib.filter (l: l != "") (lib.splitString "\n" etc.text);
            unitIdentity =
              if nixos then
                {
                  computed = cominUnitIdentity unit;
                  named =
                    if lib.length (unit.serviceConfig.Environment or [ ]) == 1 then
                      lib.removePrefix "${cominUnitVariable}=" (lib.head unit.serviceConfig.Environment)
                    else
                      null;
                }
              else
                {
                  computed = cominJobIdentity daemon environment;
                  named = environment.${cominUnitVariable} or null;
                };
            signersRestart =
              if nixos then
                lib.mapNullable (unit: lib.splitString " " unit.serviceConfig.ExecStart) (
                  hostConfig.systemd.services.fleet-converge-signers or null
                )
              else
                lib.mapNullable (job: lib.splitString " " job.command) (
                  hostConfig.launchd.daemons.fleet-converge-signers or null
                );
            postBuild = pathString cfg.postBuildCommand;
            postDeployment = pathString cfg.postDeploymentCommand;
            nixConfig = parseNixConfig (environment.NIX_CONFIG or "");
            nix = nixOf;
            memoryMax = if nixos then unit.serviceConfig.MemoryMax or null else null;
            evalLock = nixos && hostConfig.services.nixEvalLock.enable;
            gateScheduled =
              if nixos then
                hostConfig.systemd.timers ? fleet-converge-gate
              else
                hostConfig.launchd.daemons ? fleet-converge-gate;
            gateFindsWatcher =
              let
                path =
                  if nixos then
                    hostConfig.systemd.services.fleet-converge-gate.environment.PATH or ""
                  else
                    hostConfig.launchd.daemons.fleet-converge-gate.serviceConfig.EnvironmentVariables.PATH or "";
              in
              lib.elem "${packages.fleet-deploy-watch}/bin" (lib.splitString ":" path);
            watcher = if nixos then null else hostConfig.vanixiets.fleetDeployWatch or null;
            watcherEtc = lib.optionalAttrs (!nixos) (
              lib.mapAttrs (_: file: if file.enable then file.text else null) (
                lib.filterAttrs (file: _: lib.hasPrefix "fleet-deploy-watch/" file) hostConfig.environment.etc
              )
            );
          };
      activationFiles = lib.optionals (lib.elem name hosts) (
        activationFilesFrom name (config.flake.lib.secretsBackend.generatorsOf hostConfig)
      );
    };

  # Judge of `buildNeeds` over the build host's `units` and, for each unit of
  # nixbot's own, what it `asks` for.
  buildNeedsProblems =
    {
      buildNeeds,
      leftOut,
      units,
      asks,
    }:
    map (unit: "${buildHost} has no ${unit}, which flake.lib.fleetConvergence.buildNeeds names") (
      lib.subtractLists units buildNeeds
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (
        unit: asked:
        map (
          other:
          "${buildHost}'s ${unit} depends on ${other}, which is neither in flake.lib.fleetConvergence.buildNeeds nor in buildNeedsLeftOut"
        ) (lib.subtractLists (buildNeeds ++ lib.attrNames leftOut) asked)
      ) asks
    );
  # What nixbot's units ask for: Requires=, Wants= and BindsTo=, however the
  # configuration states them.
  nixbotAsks =
    hostConfig:
    lib.concatMapAttrs
      (
        type: suffix:
        lib.mapAttrs'
          (
            name: unit:
            lib.nameValuePair "${name}.${suffix}" (
              lib.concatMap
                (
                  kind:
                  lib.filter (other: other != "") (lib.splitString " " (toString (unit.unitConfig.${kind} or "")))
                )
                [
                  "Requires"
                  "Wants"
                  "BindsTo"
                ]
            )
          )
          (
            lib.filterAttrs (
              name: _: name == "nixbot" || lib.hasPrefix "nixbot-" name
            ) hostConfig.systemd.${type}
          )
      )
      {
        services = "service";
        sockets = "socket";
        timers = "timer";
      };

  failures =
    name: hostConfig:
    let
      packages = packagesOf name;
    in
    lib.optionals (name == buildHost) (buildNeedsProblems {
      inherit buildNeeds;
      leftOut = buildNeedsLeftOut;
      units = lib.attrNames hostConfig.systemd.units;
      asks = nixbotAsks hostConfig;
    })
    ++ hostProblems {
      inherit name signers;
      facts = factsOf name hostConfig;
      isEnrolled = lib.elem name enrolled;
      gate = lib.getExe packages.fleet-converge-gate;
      health = lib.getExe packages.fleet-converge-health;
      signersRestart = lib.getExe packages.fleet-converge-health.signers;
      isObserveOnly = lib.elem name observeOnly;
      gateWaits = packages.fleet-converge-gate.waitingValues;
    };

  # The system the host ran and what had failed (the NixOS units or the darwin
  # org.nixos.* jobs) when the gate armed the watcher, written by the gate and
  # read by it and fleet-converge-health.
  failedAtArm = "/run/fleet-converge/failed-at-arm.json";
  # The generation comin's post-build command hands to the gate's own unit or
  # job, which waits up to submitWait seconds for comin to submit it.
  afterBuild = "/run/fleet-converge/after-build.json";
  # The gate's refusal of the pending generation, kept where a reboot leaves
  # it, unlike /run, so a laptop that restarts within the hour still posts.
  refusal = "/var/lib/fleet-converge/refusal.json";
  # Every word a gate refuses with, for those who show why a host waits.
  # checks.x86_64-linux.fleet-converge-gate compares the list with the
  # program's own.
  waitCodes = [
    "record"
    "trailer"
    "observe-only"
    "deploying"
    "hold"
    "watcher"
    "activating"
    "rejected"
    "unproven"
    "other-files"
    "off-main"
    "unproposed"
    "backward"
    "needs-push"
    "machine-key-unknown"
    "machine-key"
    "laptop-active"
    "laptop-battery"
    "no-session"
    "nixbot-unknown"
    "nixbot-step"
    "nixbot-busy"
    "no-watcher"
  ];
  # The series in which the gate says why the host waits, and since when.
  waitingSeries = "vanixiets_converge_waiting_since_timestamp_seconds";

  # Read by both fleet-converge-gate and fleet-converge-health: what the
  # start-up step of a confirmed release (start_up.py) works on.
  # startUpTimeout is how long the step may take before it is told to stop,
  # and startUpGrace how long it then has before it is killed. The grace is
  # long, since a boot loader's installer on a slow disk is broken by the kill
  # alone. In the gate's case both times pass while the gate holds the deploy
  # record's lock, on which every hold and activation line waits.
  # startUpPosted names the generation whose failed step was posted; it goes
  # with a restart, as the verdicts of the watcher do.
  startUpConfig = {
    currentSystem = "/run/current-system";
    profile = "/nix/var/nix/profiles/system";
    startUpTimeout = 120;
    startUpGrace = 60;
    startUpPosted = "/run/fleet-converge/start-up-posted";
    post = "/etc/${postConfigEtc}";
  };

  # What fleet-converge-gate reads on a host, installed under
  # /etc/${gateConfigEtc} by the host's convergence module. keyFile is the file
  # its configuration gives sops-nix as sops.age.keyFile; keyJson is the file
  # that names its machine keys at a commit, from the repository's top.
  gateConfigOf =
    name: keyFile:
    {
      host = name;
      inherit keyFile;
      keyJson = inSource "sops/machines/${name}/key.json";
      laptop = lib.elem name laptops;
      observeOnly = lib.elem name observeOnly;
      nixbotMetrics = if name == buildHost then nixbotMetrics else null;
      idleSeconds = idleSecondsOf name;
      record = "/var/log/deploy-record.jsonl";
      log = "/var/log/fleet-converge-gate.log";
      activationWait = 7200;
      confirmWindow = 300;
      inherit failedAtArm afterBuild refusal;
      submitWait = 30;
      refusalPostAfter = 3600;
      # The code of the pending generation's refusal and since when it is this
      # one, for the series waitingSeries.
      waiting = "/var/lib/fleet-converge/waiting.json";
      # Written when no generation waits. A start by the clock, one a minute,
      # judges only when this file is missing or this many seconds old: with the
      # seconds a run takes, every fifth start.
      idle = "/run/fleet-converge/idle";
      idleInterval = 270;
      # Where the rollback watcher keeps the verdicts; /var/run is /run on NixOS.
      verdicts = "/var/run/fleet-deploy";
      # Held by switch-to-configuration for its whole run; no Mac has it.
      activationLock = "/run/nixos/switch-to-configuration.lock";
      inherit (startUpConfig)
        currentSystem
        profile
        startUpTimeout
        startUpGrace
        startUpPosted
        post
        ;
    }
    // lib.optionalAttrs (name == buildHost) {
      inherit buildNeeds;
      nixbotBusyLimit = if nixbotBusyEnds then nixbotBusyLimit else null;
      # How long the dry activation of a release may take. The deploy record's
      # lock is held meanwhile, for which a deploy waits 600 s.
      dryActivateTimeout = 120;
    };

  # What fleet-converge-health reads on a host of `class` ("nixos" or
  # "darwin"), installed under /etc/${healthConfigEtc} by the host's
  # convergence module. The probes are the source repository, asked for its refs
  # through git, and the cache's info file; the collector is the otel-collector agent's unit
  # or launchd job.
  healthConfigOf = name: class: {
    host = name;
    inherit class;
    record = "/var/log/deploy-record.jsonl";
    settle = 60;
    # How long after the settle a unit that failed in the switch has to work
    # again. confirmWindow counts from the end of the switch, and the
    # settle, this and cominTimeout fit into it.
    # Such a unit counts as working once it stayed active for `steady` seconds
    # of these, so one that fails soon after each start does not.
    recover = 90;
    steady = 15;
    probeTimeout = 10;
    probeInterval = 5;
    # The longest a `comin status` read may take; no answer rejects the
    # generation.
    cominTimeout = 10;
    inherit failedAtArm;
    probes = {
      forge = {
        inherit (source) address;
        environment = sourceEnvironment;
      };
      cache = "${config.flake.lib.fleetDeployer.requestConfig.cacheStore}/nix-cache-info";
    };
    collector = if class == "nixos" then "opentelemetry-collector" else "org.nixos.otelcol";
    inherit (startUpConfig)
      currentSystem
      profile
      startUpTimeout
      startUpGrace
      startUpPosted
      post
      ;
  };
in
{
  fleetObligations.fleetConvergence.failures = failures;

  flake.lib.fleetConvergence = {
    inherit
      hosts
      enrolled
      observeOnly
      operator
      signers
      laptops
      cominAuth
      sourceEnvironment
      cominUnitIdentity
      cominJobIdentity
      cominUnitVariable
      sourceSlug
      built
      builtBefore
      inSource
      principal
      allowedSignersEtc
      allowedSignersLine
      allowedSignersText
      exporter
      grpcSocket
      operation
      startUpConfig
      topic
      gateConfigEtc
      healthConfigEtc
      postConfigEtc
      releaseBranch
      planProblems
      parseNixConfig
      hostProblems
      buildNeeds
      buildNeedsLeftOut
      buildNeedsProblems
      nixbotAsks
      waitCodes
      waitingSeries
      activationFilesFrom
      factsOf
      failures
      gateConfigOf
      healthConfigOf
      ;
    # How long, in seconds from a release's first refusal for nixbot's work,
    # running builds may hold it: time for one evaluation and an ordinary
    # build. In a long queue a build always runs.
    nixbotBusyLimit = 600;
    # Whether that limit holds. Without it a release that touches `buildNeeds`
    # waits until no build runs. It rests on nixbot finishing the builds that a
    # restart cut off, which vmTests.x86_64-linux.nixbot-restart shows. Turn it
    # off while a pin of nixbot fails that test.
    nixbotBusyEnds = true;
    # The repository the converging hosts and the deploys read. `address` is
    # https:// or SSH; for SSH the forge's host key must be declared on every
    # host that reads the repository. `directory` holds the flake, "." for the
    # repository's top. `credential` is the path, on each of those hosts, of a
    # token for https:// or of a private key for SSH; null reads without one.
    # The hand deploy uses the person's own git credentials instead.
    source = {
      address = "https://github.com/sciexp/vanixiets.git";
      directory = ".";
      credential = null;
    };
    problems = planProblems {
      inherit
        hosts
        enrolled
        observeOnly
        steeringKeys
        ;
      inherit (config.flake.lib.fleetConvergence) signers;
      inherit (config.flake.lib.fleetConvergence) source;
    };
  };
}
