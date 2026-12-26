# flake.lib.fleetConvergence: which hosts converge to the vetted `deploy`
# branch by pulling it with comin, in which order, and the judge of each
# host's convergence settings.
#
# `hosts` and `waves` are the whole plan; `enrolled` is how far it has gone.
# A host joins `enrolled` in the commit that enables comin on it, so every
# machine check stays green before and after. `observeOnly` hosts run comin
# with the gate refusing everything.
#
# The judge runs on every machine check: the comin settings only on enrolled
# hosts, comin's absence on every other host, and on every host in `hosts` that
# no secret file is needed for activation, since neither a convergence nor the
# fleet deployer sends one. `problems` judges the plan's own data and is asserted
# empty by modules/checks/machines.nix.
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
    vars
    ;
  inventory = config.flake.clan.inventory.machines;

  hosts = fleetDeployer.targets;
  waves = [
    [
      "argentum"
      "pyrite"
    ]
    [ "cinnabar" ]
    [ "rosegold" ]
    [ "magnetite" ]
  ];
  enrolled = [
    "pyrite"
    "cinnabar"
    "magnetite"
  ];
  observeOnly = lib.subtractLists enrolled hosts;
  # The account whose steering keys, each held by a security key, sign a
  # release.
  operator = "crs58";
  inherit (config.flake.users.${operator}.meta) steeringKeys;
  signers = steeringKeys;

  laptops = lib.filter (name: lib.elem "laptop" config.flake.lib.hosts.${name}.tags) hosts;
  lastHost = "magnetite";

  # Read back through the flake, so a check can render every reader below with
  # another source.
  inherit (config.flake.lib.fleetConvergence) source;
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
  # `<owner>/<repository>`, as the forge and the build service name it.
  sourceSlug = lib.head (
    builtins.match ".*[/:]([^/:]+/[^/]+)" (lib.removeSuffix ".git" source.address)
  );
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
  # What comin does with a release on NixOS: activate it, with no boot entry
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

  # The waves as the spec orders them. `waves` is judged against this list, so
  # a change to either alone fails the machine checks.
  plan = [
    [
      "argentum"
      "pyrite"
    ]
    [ "cinnabar" ]
    [ "rosegold" ]
    [ "magnetite" ]
  ];

  waveOf =
    waves: name:
    let
      found = lib.filter (i: lib.elem name (lib.elemAt waves i)) (lib.range 0 (lib.length waves - 1));
    in
    if found == [ ] then null else lib.head found + 1;
  branchOf = wave: if wave == 1 then "deploy" else "deploy-wave-${toString wave}";

  # The branch every converging host follows. The waves' branches move with it
  # and no host reads them.
  releaseBranch = "deploy";

  # The order of `waves` with the named hosts removed and empty waves dropped.
  without =
    names: ws: lib.filter (w: w != [ ]) (map (w: lib.sort lib.lessThan (lib.subtractLists names w)) ws);

  # Judge of the plan's data:
  # - every host of `hosts` in exactly one wave, and no other name in a wave;
  # - the last wave exactly [ lastHost ];
  # - the other hosts in the plan's order, blaming each host whose removal
  #   restores it; judged only when every host is in exactly one wave;
  # - `enrolled` and `observeOnly` within `hosts`;
  # - the first wave with a converging host (enrolled, not observe-only) is
  #   the first wave, since a wave with none passes deploy's head to the next
  #   at once and that wave would converge without waiting for any host;
  # - `signers` exactly `steeringKeys`, so a signer is declared nowhere else;
  # - `source` exactly `sourceFile`, so the hand deploy reads the repository the
  #   hosts read, and its credential presented to https:// or SSH alone.
  planProblems =
    {
      hosts,
      waves,
      plan,
      lastHost,
      enrolled,
      observeOnly,
      signers,
      steeringKeys,
      source,
      sourceFile,
    }:
    let
      counts = name: lib.length (lib.filter (lib.elem name) waves);
      membership = lib.concatMap (
        name:
        let
          n = counts name;
        in
        lib.optional (n == 0) "${name} is in no wave"
        ++ lib.optional (n > 1) "${name} is in ${toString n} waves"
      ) hosts;
      strangers = lib.subtractLists hosts (lib.unique (lib.concatLists waves));
      last = lib.optionals (waves != [ ]) (lib.last waves);
      lastProblems = lib.optional (
        lib.elem lastHost hosts && last != [ lastHost ]
      ) "${lastHost} is not alone in the last wave";
      others = lib.remove lastHost hosts;
      ordered = without [ lastHost ] waves == without [ lastHost ] plan;
      blamed = lib.filter (
        name: without [ lastHost name ] waves == without [ lastHost name ] plan
      ) others;
      orderProblems = lib.optionals (membership == [ ] && strangers == [ ] && !ordered) (
        if blamed == [ ] then
          [ "the waves are not in the order ${builtins.toJSON plan}" ]
        else
          map (
            name: "${name} is in wave ${toString (waveOf waves name)}, not wave ${toString (waveOf plan name)}"
          ) blamed
      );
      outside =
        what: names:
        map (name: "${name} is ${what} but not a converging host") (lib.subtractLists hosts names);
      convergingIn = lib.filter (name: lib.elem name enrolled && !lib.elem name observeOnly);
      leading = lib.findFirst (i: convergingIn (lib.elemAt waves i) != [ ]) null (
        lib.range 0 (lib.length waves - 1)
      );
      leadProblems = lib.optionals (leading != null && leading > 0) (
        map (
          name:
          "${name} converges in wave ${toString (leading + 1)} while no earlier wave has a converging host, so its wave would converge without waiting for any host"
        ) (convergingIn (lib.elemAt waves leading))
      );
    in
    membership
    ++ map (name: "${name} is in a wave but not a converging host") strangers
    ++ lastProblems
    ++ orderProblems
    ++ leadProblems
    ++ outside "enrolled" enrolled
    ++ outside "observe-only" observeOnly
    ++
      lib.optional (signers != steeringKeys)
        "flake.lib.fleetConvergence.signers is not ${operator}'s meta.steeringKeys, the one place a release signer is declared"
    ++
      lib.optional (source != sourceFile)
        "flake.lib.fleetConvergence.source is not what modules/lib/_fleet-source.nix says, which the hand deploy imports"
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
  # running comin was started from another one.
  cominUnitVariable = "FLEET_CONVERGE_COMIN_UNIT";
  cominUnitIdentity =
    unit:
    builtins.hashString "sha256" (
      builtins.toJSON {
        inherit (unit) environment;
        serviceConfig = removeAttrs unit.serviceConfig [ "Environment" ];
      }
    );

  # Per-host judge over `facts`:
  #   class                 "nixos" or "darwin"
  #   configurationRevision system.configurationRevision
  #   comin                 null when comin is not enabled, else
  #     remotes             [ { url; credentials; branch; operation; testing; } ], credentials the paths its `auth` names
  #     directory           repositorySubdir
  #     confirmer           deployConfirmer.mode
  #     exporter            { address; port; }
  #     grpcSocket          { mode; group; } of comin's gRPC socket
  #     gpgKeys             gpgPublicKeyPaths
  #     allowedSignersPath  sshAllowedSignersPath
  #     allowedSignersFile  the store path of the file under /etc/${allowedSignersEtc}, or null
  #     allowedSigners      that file's lines, or null
  #     signersRestart      the command line of the unit or job that restarts comin for what changed, as a list, or null
  #     unitIdentity        { computed; named; }: cominUnitIdentity of comin's unit and the one in its environment, or null (NixOS)
  #     postBuild           postBuildCommand, as a string, or null
  #     postDeployment      postDeploymentCommand, as a string, or null
  #     nixConfig           NIX_CONFIG of comin's process, parsed
  #     nix                 "locked" (nix-eval-locked), "stock" (flake.lib.fleetNix) or another name: the `nix` comin runs first
  #     memoryMax           MemoryMax of comin's unit, or null (NixOS)
  #     evalLock            whether the host evaluation lock is enabled (NixOS)
  #     gateScheduled       whether the gate's timer or launchd job is declared
  #   activationFiles       the committed paths of the secret files its generators need for activation, for a host in `hosts`, else [ ]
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
      # comin reads the file once, when it starts. On NixOS its unit names
      # the file by store path, so a changed list changes the unit and its
      # identity, for which fleet-converge-signers restarts comin. On darwin a changed launchd job
      # is unloaded during the activation, which comin runs as its child, so
      # the job names the fixed path.
      signersPath = if nixos then c.allowedSignersFile else "/etc/${allowedSignersEtc}";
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
              lib.optional (nixos && r.operation != operation)
                "${name}'s comin deploys ${r.branch} with the operation ${r.operation}, not ${operation}, so a release would be the system it starts from before it is confirmed"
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
        ++ lib.optional (
          software != [ ]
        ) "${name}'s comin accepts keys no security key holds: ${lib.concatStringsSep ", " software}"
        ++ lib.optional (c.allowedSignersPath != signersPath) (
          if nixos then
            "${name}'s comin does not name its allowed-signers file by store path, so a changed list would not change its unit"
          else
            "${name}'s comin does not read its allowed signers from /etc/${allowedSignersEtc}, so a changed list would unload its job during a deployment"
        )
        ++
          lib.optional
            (
              c.signersRestart != [
                signersRestart
                (if nixos then c.unitIdentity.computed else c.allowedSignersFile)
              ]
              || nixos && c.unitIdentity.named != c.unitIdentity.computed
            )
            "${name} does not run fleet-converge-signers on what its comin starts with, so comin would keep a configuration or a list of signers that a push deploy or a rollback replaced"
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
        ++ lib.optional (!nixos && c.nix != "stock") "${name}'s comin runs ${c.nix}, not flake.lib.fleetNix"
        ++ lib.optional (nixos && c.memoryMax == null) "${name}'s comin unit has no MemoryMax"
        ++ lib.optional (nixos && !c.evalLock) "${name} runs comin without the host evaluation lock"
        ++ lib.optional (!c.gateScheduled) "${name} does not schedule fleet-converge-gate"
        ++
          lib.optional (!isObserveOnly && !lib.elem "machine-key" gateWaits)
            "${name} converges with a fleet-converge-gate that does not know the wait for a machine key, so it would read a deploy record that holds one as unreadable";
    in
    lib.optional (facts.activationFiles != [ ])
      "${name} declares ${lib.concatStringsSep ", " facts.activationFiles}, needed for activation, which neither a convergence nor the fleet deployer sends: clan uploads such a file only at install, in a hand deploy or with `clan vars upload`"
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
      stockBin = "${config.flake.lib.fleetNix hostConfig.nixpkgs.pkgs}/bin";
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
          if first == stockBin then "stock" else first;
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
                null;
            signersRestart =
              if nixos then
                lib.mapNullable (unit: lib.splitString " " unit.serviceConfig.ExecStart) (
                  hostConfig.systemd.services.fleet-converge-signers or null
                )
              else
                lib.mapNullable (job: job.serviceConfig.ProgramArguments) (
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
          };
      activationFiles = lib.optionals (lib.elem name hosts) (
        activationFilesFrom name (config.flake.lib.secretsBackend.generatorsOf hostConfig)
      );
    };

  failures =
    name: hostConfig:
    let
      packages = packagesOf name;
    in
    hostProblems {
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

  # Read by both fleet-converge-gate and fleet-converge-health: what the
  # start-up step of a confirmed release (start_up.py) works on. startUpTimeout
  # is how long the step may take before it is told to stop, and startUpGrace how
  # long it then has before it is killed, long since a boot loader's installer
  # on a slow disk is broken by the kill alone; in the gate's case both pass while it holds the
  # deploy record's lock, on which every hold and activation line waits.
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
  gateConfigOf = name: keyFile: {
    host = name;
    inherit keyFile;
    keyJson = inSource "sops/machines/${name}/key.json";
    laptop = lib.elem name laptops;
    observeOnly = lib.elem name observeOnly;
    nixbotMetrics = if name == lastHost then nixbotMetrics else null;
    idleSeconds = 1800;
    record = "/var/log/deploy-record.jsonl";
    log = "/var/log/fleet-converge-gate.log";
    activationWait = 7200;
    confirmWindow = 300;
    inherit failedAtArm afterBuild refusal;
    submitWait = 30;
    refusalPostAfter = 3600;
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
    # again. confirmWindow counts from the relink of the running system, so
    # the settle, this and cominTimeout leave room in it for the units' starts.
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
      waves
      enrolled
      observeOnly
      operator
      signers
      laptops
      lastHost
      cominAuth
      sourceEnvironment
      cominUnitIdentity
      cominUnitVariable
      sourceSlug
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
      plan
      branchOf
      releaseBranch
      planProblems
      parseNixConfig
      hostProblems
      activationFilesFrom
      factsOf
      failures
      gateConfigOf
      healthConfigOf
      ;
    source = import ./_fleet-source.nix;
    problems = planProblems {
      inherit
        hosts
        waves
        plan
        lastHost
        enrolled
        observeOnly
        steeringKeys
        ;
      inherit (config.flake.lib.fleetConvergence) signers;
      inherit (config.flake.lib.fleetConvergence) source;
      sourceFile = import ./_fleet-source.nix;
    };
  };
}
