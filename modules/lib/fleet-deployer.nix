# Who may have which host deployed by the fleet deployer on cinnabar, and the
# per-host judge the machine checks assert (openspec change
# delegate-fleet-deploys, design D1-D13).
#
# Targets are derived, never listed: every NixOS or darwin inventory machine
# that is enabled (flake.fleet.hosts.<name>.cloud.enabled for a cloud machine,
# present in the inventory otherwise), minus the deployment controller
# stibnite and the reserved name blackphos, which has no machine.
# Re-enabling a cloud machine makes it a target with no edit here.
#
# Reach is a role policy over flake.lib.hosts.<name>.primaryUser: a shared
# server (no primary user) is reachable by every operator; a personal machine
# by its primary user and by the admin. Requesters are the people who hold a
# request credential (an omnigent worker's `<worker>-deploy-request` key);
# christophersmith reaches argentum by the policy but holds no credential.
#
# A requester's steering keys are the person's own, `flake.users.<account>.meta.steeringKeys`,
# one per security key the person carries: each private half is generated
# by the person on a security key and held by no account an agent session
# runs as. Their forced command releases holds on the hosts the requester
# reaches and deploys nothing, and each must differ from every login,
# signing and deploy-request key and from every other steering key.
#
# The deployer's own keys are generated on cinnabar and only their public
# halves are written here (design D2). Until they are, `keys` is null and no
# host accepts a deployer key; the obligation then only checks that no host
# carries one. A requester's public key is read from its generator's public
# file and is null until the key is generated; each steering key renders one
# line.
{
  config,
  lib,
  ...
}:
let
  inherit (config.flake.lib)
    hosts
    mesh
    ztRecords
    vars
    accountOf
    ;
  inherit (config.flake.lib.commitSigningObligations) keyMaterial;
  users = config.flake.users;
  inventory = config.flake.clan.inventory.machines;

  deployerHost = "cinnabar";
  account = "fleet-deployer";
  excluded = [
    "stibnite"
    "blackphos"
  ];
  admin = "cameron";
  operators = [
    "cameron"
    "janettesmith"
  ];
  # People whose agent sessions hold a request credential: one per omnigent
  # worker owner (flake.fleet.workers, modules/lib/fleet-workers.nix).
  requesterNames = lib.attrNames config.flake.fleet.workers;

  # The public halves of the deployer's keys, generated on cinnabar by
  # fleet-deployer-keys. Setting this to null withdraws every target's trust
  # in the deployer. `ssh.current` is the key the deployer is to use, and
  # `ssh.previous`, while not null, the key it is moving from: every target
  # authorizes both, so no deploy finds a target refusing the key the
  # deployer offers while its own configuration moves from one to the
  # other, and `previous` is dropped once the deployer no longer offers it.
  keys = {
    age = "age1pq1g9n9uvj8frdu4y7c095yawyzqz92k2q3jjsv5chw2526mvuu2mf5p37yh6k6zkprgd9yu9s2qevnnfxthxvnxq2jwclaq8zatnfegxhtgce2w3p052vmwxdyv2m8w6wcvsxs3jfm2cartaddzmfe24thpuxgv5yuqpz5r9svatgxlk48hf7w52ka6qukjek237gzkkgmrrl5xsa5zs8qm2qmrwvk82ex40fjxs4mayrugfvpmmjvjkuttt2tsg7qt39es5rfutu4ktnf5da3ykdmsk2sr6rtevr5f0rggae3z4lf544ajsj2yq55teyzhh4ajqgx9d37yq69wkakqes59s5w0g5f6pswn66dc4jysurv46tmz0y37l8hk8q95j666ejuksqq897e2j7mn6xguakgwkvq2e2qz8k5tq0pglpu4f3hw2fhxtezqjwquullfvtxq0wx88hh4sq4fyr2kj0fh37r4kg69u0sctpnynnl73lu5tzepxj3adwf3dd7kvqx0fm6neqmjcwqlsu2kws2x0pjpyukxpyhhg56umn34729zgz8ssazn6sttf6rsnpmdrxftq5sya76pv649mu9mm6ux3pjxj6vdyxfkcf7tqf8x0my4qmvrnu6ceg5esnwcfq90nmyfwhqxmz84xj80jfu7hnvkuey5spqs285y22unhz08kty9lq5hk064yq59tr279svd3f9gs3ynaujzl80xfq7khqgk8kxtwvgyqpugxq9lwsgfynrtvff067erawvzlzaffhmtlp90scpnsg4d9njyvclw09yyvtcsvqjqtqnd7hujwwydxt7cgqeu2z45p95h5w2gpxswkx8wf5kjgvka5t53qyxwazhs5ta3cq8d3mur77qhns6fqv969yytq2p5dg3uqfcp6hrnqveqw2ljs4epcrmpv0ftugnhwwtj2h2u45p8nss6sfhzw3ewqt28wyxzx4fzn5jqknfrnnqwn8ejymdnv9rctukeu5ezngqcxjx6s9wclzm7hde8gu2pau9g0pfv99tperda6cv7dcg9guvjcy7cm8ta6srhs5nj6zkyu4uhf7mcumm4yae77u4al85k5ydsf9fj2f8dgy739fx3wypnys3yqtxjc5ekw4r9rm4kzeh5cp75tjyzw0art9mtwavyq06ccujqx0kdnyx5pjt9zynu9dmvetdy9fdtg9dfdzu6cme7e7zv08rx590kzq2qcchyfqqt9syhxwckw8mxv3n07xy2sctrx62jkk53nyf264rkxaa069gcdxue3qjvdgqvk96jn9awldm2tp5e9pfr2mg3gjwvfeu6urs55xyzcq5cj72jy076qej3hjx8n7s9ttw0qpp26vqrdd5rtp27ucmtsagv0rz7xt0uej527syg7r3y2tacnfc48xyucyk9pfzhfuth66h4plv4jev9yexdyuh7rry332mhxzmtgnvq3ftahg6pqxrz2fgnn4t2kx004jew5ach3xcsvgfjr75cqnysc6ykvacyn0zg4endwa343ydn7c28tgqddg9pem43nxdccqft6qfwkqrsmdg5v7ntpx7zpjq3qg43p556r0qqn2tscfeeddjpzsrv2y2p3h6y9swx8yt30y067d9367rzvmu2vj7nrahxwrkdupcr36c8tzh5z708sdfrpey66fenmq9j9s4y5sfweghgd873f33turm9l7vxsr4kyeyfpgevg70lajg4vlxdhtzg88ta3ruup6w2fc95tlmgx6g33hq0s8ksfccr4v20pj5xy4xdvynsemy8v2wd3g228wmwq9xxp82nq6l0yqmx4l36fpl2lhhyg6vaxfduh3jfw8ghzhye206p3ccs95zcv2dhxn63nkaej5890670d03d25h7zw4c2lcx8lxptkly9zl6clhzv8wu9zu";
    ssh = {
      current = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQCvkfEZGuR+Hqq54Z7xqfdTNDcT9yhq9RRf3sHAYpUP9wN7cfvLHD90u/1eXSQCGjO60yVUctIP0y0FFA4PuhuTvUb+GdcPo7vi574lCKb909cTI3xKHVhmwbef4ZFCsHRedd8d1GFB+MJqCFyiRnNmLAt03J5hGZX4tWQChQS0yYdFR9lWwG2irTHgHsnMIC+Jrvy8Zc0WAs86qvrudWoUCP2CpYy5ORfZJ4iaXUGFyrdVTXEhDg4O7UzBUZw1/aydcYsXs0edWbt4nXAq1VOX1/pKlj22IkaSAd8gtCqy3NSUDJNHmcxvuxO+MEGXxA43VNS0xERXQOblKp7dlMSoXXcJnf0C5hBlVAik6tyzZYqRxV4sXsam7lH+FGDZYwV+Kq8A/Ss8ShcjvpIj0yb6xC86gwHkgr7Oxt2ycO64T6hHo2KQ3qpu22M3CHetVesKXAQeqlvKblZKUwmf5r04wDlV5X+ZxENjU5mKzNL+c3XC8P1zvJqTL0EHehj7fVfB1gbn05ost5irZ2XOsGDW7Dxg9wAAU9fKh1FRjedhZyVBQMoSGsXBs8l2+hngMu9VgeWhnIkpHdmlKhT7FLfweWiDb1oRj7iRVqXK0SQOkYJ/mYNvqtf3vAnTGmS5Wua0/l4tWM6SWco7fhdmd4cfL6iuHvjEXg61LnL0DbF/1w== fleet-deployer@cinnabar";
      previous = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAnu4jxBMb1qSCgURz/E7mqrQvakcuuand4ZWFby+eGR fleet-deployer@cinnabar";
    };
  };

  enabledOf = name: hosts.${name}.cloud == null || hosts.${name}.cloud.enabled;

  classOf = name: inventory.${name}.machineClass;
  isTarget =
    {
      enabledOf,
      excluded,
      classOf,
    }:
    name:
    lib.elem (classOf name) [
      "nixos"
      "darwin"
    ]
    && enabledOf name
    && !lib.elem name excluded;

  targetsFrom = args: names: lib.filter (isTarget args) (lib.sort lib.lessThan names);

  targets = targetsFrom { inherit enabledOf excluded classOf; } (lib.attrNames inventory);
  disabled = lib.filter (name: !enabledOf name) (lib.attrNames inventory);

  # The role policy as data: which requesters each kind of target admits.
  reachRule =
    {
      operators,
      admin,
    }:
    requester: primaryUser:
    if primaryUser == null then
      lib.elem requester operators
    else
      requester == primaryUser || requester == admin;
  rule = reachRule { inherit operators admin; };
  reachOf = requester: lib.filter (name: rule requester hosts.${name}.primaryUser) targets;

  requestKey = owner: {
    generator = "omnigent-${owner}-deploy-request";
    file = "key.pub";
  };
  requestKeyOf =
    owner:
    if vars.exists (requestKey owner // { secret = false; }) then
      lib.trim (vars.public (requestKey owner))
    else
      null;

  requesters = lib.genAttrs requesterNames (name: {
    sshPublicKey = requestKeyOf name;
    steeringKeys = users.${accountOf name}.meta.steeringKeys or [ ];
    machines = reachOf name;
  });

  # Steering keys that are another key too: each must differ from every
  # requester's session key, every other steering key (the requester's own
  # included) and every key in `others` (the people's login, signing and
  # retired signing keys). A message names the key by its comment, or by its
  # position in the person's list when it has none.
  steeringProblems =
    { requesters, others }:
    let
      sessionKeys = lib.filter (key: key != null) (lib.mapAttrsToList (_: r: r.sshPublicKey) requesters);
      steering = lib.concatLists (
        lib.mapAttrsToList (
          name: r:
          lib.imap1 (index: key: {
            inherit name index key;
          }) r.steeringKeys
        ) requesters
      );
    in
    lib.concatMap (
      s:
      let
        elsewhere =
          sessionKeys
          ++ others
          ++ map (o: o.key) (lib.filter (o: o.name != s.name || o.index != s.index) steering);
        comment = lib.concatStringsSep " " (lib.drop 2 (lib.splitString " " s.key));
        label = if comment == "" then toString s.index else "\"${comment}\"";
      in
      lib.optional (lib.elem (keyMaterial s.key) (map keyMaterial elsewhere)) "${s.name}'s steering key ${label} is also a session, login, signing or other steering key"
    ) steering;

  # Address ranges a request may come from (the tincr mesh and, until
  # ZeroTier is retired, ZeroTier's /64 and IPv4 /24), and the addresses the
  # deployer reaches targets from.
  zerotierNetwork = lib.concatStringsSep ":" (
    lib.take 4 (lib.splitString ":" hosts.${deployerHost}.zerotier.address)
  );
  deployerZtV4 = lib.findFirst (
    r: r.name == "${deployerHost}.zt" && lib.hasInfix "." r.address
  ) null ztRecords;
  zerotierV4Network =
    lib.concatStringsSep "." (lib.take 3 (lib.splitString "." deployerZtV4.address)) + ".0/24";
  requestSources = [
    (mesh.prefixOf mesh.instance)
    "${zerotierNetwork}::/64"
    zerotierV4Network
  ];
  deployerAddresses = lib.unique (
    [ hosts.${deployerHost}.address ]
    ++ map (r: r.address) (lib.filter (r: r.name == "${deployerHost}.zt") ztRecords)
  );

  # The authorized_keys line a target's deploy account carries for one of the
  # deployer's keys. On the deployer host itself the deployer reaches
  # `<host>.zt` over loopback (the host maps its own name to 127.0.0.2), so
  # that line also admits loopback; every other target admits only the
  # deployer's addresses.
  loopbackAddresses = [
    "127.0.0.1"
    "::1"
  ];
  targetKeyOptions =
    onDeployer:
    ''from="${
      lib.concatStringsSep "," (deployerAddresses ++ lib.optionals onDeployer loopbackAddresses)
    }",restrict '';
  targetKeyLine = onDeployer: sshPublicKey: targetKeyOptions onDeployer + sshPublicKey;
  # The line the deployer account carries for one requester's session key.
  requestKeyLine =
    name: sshPublicKey:
    ''restrict,from="${lib.concatStringsSep "," requestSources}",command="${requestCommand} ${name}" ${sshPublicKey}'';
  # The line it carries for one of a requester's steering keys, which only
  # releases and needs the security key's user verification for every use.
  steeringKeyLine =
    name: sshPublicKey:
    ''restrict,verify-required,from="${lib.concatStringsSep "," requestSources}",command="${requestCommand} --steering ${name}" ${sshPublicKey}'';
  # Absolute, because sshd runs a forced command through a non-login shell.
  requestCommand = "/run/current-system/sw/bin/fleet-deploy-request";

  keyDirMode = "0700";
  keyUMask = "0277";

  # The key's base64 body, so a line carries it whatever its options.
  keyBody = key: lib.elemAt (lib.splitString " " key) 1;
  carries = key: line: lib.hasInfix (keyBody key) line;
  # A line that is one of the deployer's: it carries a declared deployer key,
  # or it has a deployer line's options, whatever key follows them.
  deployerShaped =
    keys: line:
    lib.any (key: carries key line) keys
    || lib.any (onDeployer: lib.hasPrefix (targetKeyOptions onDeployer) line) [
      false
      true
    ];

  # Policy judge over derived data, run on the real data by the machine
  # checks' module and on fixtures by checks.x86_64-linux.fleet-deployer-obligations.
  policyProblems =
    {
      targets,
      enabledOf,
      excluded,
      classOf,
      primaryUserOf,
      reach,
      operators,
      admin,
    }:
    let
      ruleOf = reachRule { inherit operators admin; };
    in
    lib.concatMap (
      name:
      lib.optional (!enabledOf name) "${name} is disabled but is a deploy target"
      ++ lib.optional (lib.elem name excluded) "${name} is excluded but is a deploy target"
      ++ lib.optional (
        !lib.elem (classOf name) [
          "nixos"
          "darwin"
        ]
      ) "${name} is neither NixOS nor darwin but is a deploy target"
    ) targets
    ++ lib.concatLists (
      lib.mapAttrsToList (
        requester: machines:
        lib.concatMap (
          name:
          lib.optional (!lib.elem name targets) "${requester} reaches ${name}, which is not a deploy target"
          ++ lib.optional (
            !ruleOf requester (primaryUserOf name)
          ) "${requester} reaches ${name} outside the role policy"
        ) machines
      ) reach
    );

  # Per-host judge. `facts` is what the machine's configuration declares:
  #   users        name -> list of authorized_keys lines
  #   deployerUnit { keysUMask; tmpfiles } on the deployer host, else null
  #   localSecrets the secrets `clan machines update` decrypts on the
  #                deployer for this machine, each { path; readable; }, where
  #                readable says the sops group fleet-deployers is a reader
  #   watcher      on darwin, the rollback watcher's launchd job
  #                (vanixiets.fleetDeployWatch: { domain; job; }), else null
  hostProblems =
    {
      name,
      facts,
      isTarget,
      isDarwin,
      deployUser,
      primaryUser,
      sshPublicKeys,
      requesterLines,
      isDeployer,
    }:
    let
      holders = lib.attrNames (
        lib.filterAttrs (_: lines: lib.any (deployerShaped sshPublicKeys) lines) facts.users
      );
      expectedLines = lib.sort lib.lessThan (map (targetKeyLine isDeployer) sshPublicKeys);
      deployLines = facts.users.${deployUser} or [ ];
      deployerLines = facts.users.${account} or [ ];
    in
    lib.optional (
      primaryUser != null && !(facts.users ? ${primaryUser})
    ) "${name}'s primary user ${primaryUser} has no account on it"
    ++ lib.optionals (sshPublicKeys != [ ] && isTarget) (
      map (
        secret: "${name}: ${secret.path} is decrypted by the deployer but fleet-deployers is not a reader"
      ) (lib.filter (secret: !secret.readable) facts.localSecrets)
    )
    # The darwin watcher must be a root job in launchd's system domain that
    # runs once: in a user's domain it can neither roll back nor create the
    # directory the deployer confirms in (F84).
    ++ lib.optionals (isTarget && isDarwin) (
      let
        job = if facts.watcher == null then { } else facts.watcher.job;
        args = job.ProgramArguments or [ ];
      in
      if job == { } then
        [ "${name}: the darwin rollback watcher's launchd job is not declared" ]
      else
        lib.optional (facts.watcher.domain != "system")
          "${name}: the rollback watcher is bootstrapped into ${facts.watcher.domain}, not launchd's system domain"
        ++ lib.optional (
          (job.UserName or "root") != "root"
        ) "${name}: the rollback watcher's job runs as ${job.UserName}, not root"
        ++ lib.optional (
          (job.KeepAlive or false) != false
        ) "${name}: launchd restarts the rollback watcher's job (KeepAlive)"
        ++ lib.optional (
          !(
            lib.length args == 2
            && lib.hasSuffix "/bin/fleet-deploy-watch" (lib.head args)
            && lib.last args == "--run"
          )
        ) "${name}: the rollback watcher's job does not run fleet-deploy-watch --run"
    )
    # The deploy account carries exactly one line per declared key: a missing
    # key, a second copy, a line with other options and a deployer line with
    # an undeclared key each fail.
    ++ lib.optionals (sshPublicKeys != [ ]) (
      if isTarget then
        lib.optional (holders != [ deployUser ] && holders != [ ])
          "${name}: accounts other than ${deployUser} accept the deployer's keys (${lib.concatStringsSep ", " holders})"
        ++
          lib.optional
            (lib.sort lib.lessThan (lib.filter (deployerShaped sshPublicKeys) deployLines) != expectedLines)
            "${name}: ${deployUser} does not carry exactly the deployer's key lines ${lib.concatStringsSep "; " expectedLines}"
      else
        lib.optional (holders != [ ])
          "${name} is not a deploy target but ${lib.concatStringsSep ", " holders} accept the deployer's keys"
    )
    ++ (
      if isDeployer then
        lib.optional (
          lib.sort lib.lessThan deployerLines != lib.sort lib.lessThan requesterLines
        ) "${name}: ${account}'s authorized keys are not exactly the requesters' forced-command lines"
        ++ lib.optional (
          facts.deployerUnit == null
        ) "${name} is the deployer host but does not run the deployer"
        ++ lib.optionals (facts.deployerUnit != null) (
          lib.optional (facts.deployerUnit.keysUMask != keyUMask)
            "${name}: fleet-deployer-keys runs with UMask ${toString facts.deployerUnit.keysUMask}, not ${keyUMask}"
          ++ lib.optional (
            !lib.elem "d /var/lib/${account}/keys ${keyDirMode} ${account} ${account} -" facts.deployerUnit.tmpfiles
          ) "${name}: the deployer's key directory is not declared ${keyDirMode} ${account}"
        )
      else
        lib.optional (
          facts.users ? ${account} || facts.deployerUnit != null
        ) "${name} is not the deployer host but declares the ${account} account or service"
    );

  # What `clan machines update` decrypts on the deployer (clan-core d718bcf,
  # clan_lib/vars/secret_modules/sops.py populate_dir, called with the phases
  # activation, users and services by clan_lib/vars/upload.py:21): the
  # machine key, and every secret var whose neededFor is "activation".
  # Partitioning vars are decrypted only by `clan machines install`; users
  # and services vars travel encrypted and are decrypted on the target.
  localSecretsOf =
    name: hostConfig:
    let
      generators = config.flake.lib.secretsBackend.generatorsOf hostConfig;
      varPath =
        generator: file:
        vars.relPath {
          inherit generator file;
          machine = if generators.${generator}.share then null else name;
        };
      activation = lib.concatLists (
        lib.mapAttrsToList (
          generator: spec:
          map (file: varPath generator file) (
            lib.attrNames (lib.filterAttrs (_: file: file.secret && file.neededFor == "activation") spec.files)
          )
        ) generators
      );
    in
    map (path: {
      inherit path;
      readable = builtins.pathExists (../.. + "/${path}/groups/fleet-deployers");
    }) ([ "sops/secrets/${name}-age.key" ] ++ activation);

  factsOf = name: hostConfig: {
    users = lib.mapAttrs (_: user: user.openssh.authorizedKeys.keys or [ ]) (
      lib.filterAttrs (_: user: user ? openssh) hostConfig.users.users
    );
    deployerUnit =
      if hostConfig ? systemd && hostConfig.systemd.services ? fleet-deployer-keys then
        {
          keysUMask = hostConfig.systemd.services.fleet-deployer-keys.serviceConfig.UMask or null;
          tmpfiles = hostConfig.systemd.tmpfiles.rules;
        }
      else
        null;
    localSecrets = if lib.elem name targets then localSecretsOf name hostConfig else [ ];
    watcher = hostConfig.vanixiets.fleetDeployWatch or null;
  };

  # Every key a target authorizes for the deployer.
  sshPublicKeys =
    if keys == null then
      [ ]
    else
      lib.optional (keys.ssh.previous != null) keys.ssh.previous ++ [ keys.ssh.current ];
  requesterLines = lib.concatLists (
    lib.mapAttrsToList (
      name: r:
      lib.optional (r.sshPublicKey != null) (requestKeyLine name r.sshPublicKey)
      ++ map (steeringKeyLine name) r.steeringKeys
    ) requesters
  );

  failures =
    name: hostConfig:
    hostProblems {
      inherit name sshPublicKeys requesterLines;
      facts = factsOf name hostConfig;
      isTarget = lib.elem name targets;
      isDarwin = classOf name == "darwin";
      inherit (hosts.${name}) deployUser primaryUser;
      isDeployer = name == deployerHost;
    };
in
{
  fleetObligations.fleetDeployer.failures = failures;

  flake.secretRotation.readerKeys.fleet-deployer = lib.mkIf (keys != null) {
    recipient = keys.age;
    type = "mlkem768-x25519";
    custody = [ "file" ];
    holder = "${account} on ${deployerHost}";
    roles = [ "deployer" ];
    description = "Generated on ${deployerHost} as /var/lib/${account}/keys/age-pq.key; the clan user ${account} names it.";
  };

  flake.secretRotation.secrets."outside:fleet-deployer-ssh-key" = lib.mkIf (keys != null) {
    select = "The fleet deployer's SSH login key, generated on ${deployerHost} by fleet-deployer-keys under /var/lib/${account}/keys, readable only by ${account}, never committed and held in no vault; only its public half is committed, as flake.lib.fleetDeployer.keys.ssh. It opens root on every NixOS deploy target and the deploy user on every darwin target, from ${deployerHost}'s addresses only and without a terminal or forwarding";
    origin = "generated";
    place = "host-local";
    procedure = "signing-overlap";
    class = "signing-key";
  };

  flake.lib.fleetDeployer = {
    inherit
      deployerHost
      account
      excluded
      admin
      operators
      targets
      disabled
      requesters
      keys
      requestSources
      deployerAddresses
      keyDirMode
      keyUMask
      targetKeyLine
      requestKeyLine
      steeringKeyLine
      requesterLines
      sshPublicKeys
      isTarget
      targetsFrom
      reachRule
      policyProblems
      steeringProblems
      hostProblems
      factsOf
      failures
      ;
    endpoint = {
      hostName = hosts.${deployerHost}.fqdn;
      user = account;
    };
    # Problems in the real data; asserted empty by modules/checks/machines.nix.
    problems =
      policyProblems {
        inherit
          targets
          enabledOf
          excluded
          classOf
          operators
          admin
          ;
        primaryUserOf = name: hosts.${name}.primaryUser;
        reach = lib.mapAttrs (_: r: r.machines) requesters;
      }
      ++ steeringProblems {
        inherit requesters;
        others = lib.concatMap (
          user:
          user.meta.sshKeys
          ++ lib.optional (user.meta.signingKey != null) user.meta.signingKey
          ++ map (retired: retired.key) user.meta.retiredSigningKeys
        ) (lib.attrValues users);
      };
    # What the deployer's request command reads (pkgs/by-name/fleet-deploy-request).
    requestConfig = {
      # targetHost is the address probed before the commit is evaluated (F83);
      # the address resolved from the commit is re-probed before the lock.
      targets = lib.genAttrs targets (name: {
        class = classOf name;
        inherit (hosts.${name}) deployUser targetHost;
      });
      machines = lib.attrNames inventory;
      requesters = lib.mapAttrs (_: r: r.machines) requesters;
      cacheStore = "https://cache.scientistexperience.net";
      forge = "https://github.com/cameronraysmith/vanixiets.git";
      stateDir = "/var/lib/${account}";
      runDir = "/run/${account}";
      lockWait = 600;
      slots = 2;
      probeTimeout = 10;
      settle = 60;
      confirmWindow = 300;
      activationWait = 7200;
      # After a failed confirmation the deployer reads the target until
      # confirmWindow + rollbackGrace for the watcher's return (F84).
      rollbackGrace = 60;
      # How long a deploy, its hold written, waits for comin on the target to
      # finish an evaluation, build or deployment before it ends busy.
      cominWait = 3600;
    };
  };
}
