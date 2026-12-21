# Commit signing keys: naming, the agent-free signing program, the rendered
# signers file, and the fleet obligations machines.nix asserts per host.
{ config, lib, ... }:
let
  inherit (config.flake.lib) accountOf;
  commitSigningGenerator = person: "${person}-commit-signing-key";

  # Machines with no clan machine key to receive a generated var, so their homes
  # configure no commit signing; a machine signs once it is enrolled and leaves
  # this list. Only these may omit the generated key.
  commitSigningLegacyMachines = [ "blackphos" ];

  signerLine =
    principal: options: key:
    ''${principal} namespaces="git"${options} ${key}'';

  allowedSigners =
    {
      principal,
      signingKey,
      retiredSigningKeys,
    }:
    lib.concatMapStrings (line: line + "\n") (
      lib.optional (signingKey != null) (signerLine principal "" signingKey)
      ++ map (
        retired: signerLine principal '',valid-before="${retired.validBefore}"'' retired.key
      ) retiredSigningKeys
    );

  agentFreeSshKeygen =
    pkgs:
    pkgs.writeShellScriptBin "ssh-keygen" ''
      unset SSH_AUTH_SOCK
      exec ${lib.getExe' pkgs.openssh "ssh-keygen"} "$@"
    '';

  keyMaterial = line: lib.concatStringsSep " " (lib.take 2 (lib.splitString " " line));

  # The file the repository writes for each account; the home file that only
  # an exempt account reads (Gitea's, modules/nixos/gitea.nix); and the
  # command through which nix-darwin serves the files it writes.
  declaredKeysFile = "/etc/ssh/authorized_keys.d/%u";
  homeKeysFile = "%h/.ssh/authorized_keys";
  darwinKeysCommand = "/bin/cat /etc/ssh/nix_authorized_keys.d/%u";

  # sshd_config keywords, lower-cased, that name where sshd finds a login's
  # keys or principals. Include is followed rather than judged.
  keySourceKeywords = [
    "authorizedkeysfile"
    "authorizedkeyscommand"
    "authorizedprincipalsfile"
    "authorizedprincipalscommand"
    "trustedusercakeys"
  ];

  # sshd's limit on nested Include.
  includeDepth = 16;

  words = text: lib.filter (w: lib.isString w && w != "") (builtins.split "[[:space:]]+" text);

  # The text of a file the configuration writes under /etc, or null. sshd
  # reads a relative Include path under /etc/ssh; a pattern matches no
  # written file, so it names host state.
  renderedEtc =
    hostConfig: path:
    let
      absolute = if lib.hasPrefix "/" path then path else "/etc/ssh/${path}";
      entries = lib.filter (entry: entry.enable && "/etc/${entry.target}" == absolute) (
        lib.attrValues (hostConfig.environment.etc or { })
      );
    in
    if entries == [ ] then null else (lib.head entries).text;

  # The key-source directives of sshd_config texts read in order, each
  # { origin; line; keyword; values; match; repeated; unreadable; ambiguous; }:
  # `match` is the criteria of the Match block the line falls in, or null
  # outside one, and is carried into later texts, so a later text cannot end
  # it; `repeated` marks a keyword already set in the same scope; and
  # `unreadable` is an Include path `resolve` gives no text for. An Include
  # that resolves is read in place. sshd ends a Match opened in an included
  # file with that file, and this model carries it on, so with
  # `strictIncludes` every directive after an Include whose text opens a Match
  # is `ambiguous`, naming that Include, and is judged neither way.
  keySourceDirectives =
    strictIncludes: resolve: texts:
    let
      parseText =
        depth: state:
        { origin, text }:
        lib.foldl' (parseLine depth origin) state (lib.splitString "\n" text);
      parseLine =
        depth: origin: s: line:
        let
          m = builtins.match "[[:space:]]*([A-Za-z]+)([[:space:]]*=[[:space:]]*|[[:space:]]+)(.*[^[:space:]])[[:space:]]*" line;
          keyword = lib.toLower (lib.elemAt m 0);
          values = words (lib.elemAt m 2);
          directive = {
            inherit origin keyword values;
            inherit (s) match ambiguous;
            line = lib.concatStringsSep " " (words line);
            repeated = false;
            unreadable = null;
          };
          scoped = "${toString s.match}\n${keyword}";
          include =
            s': path:
            let
              text = resolve path;
              read = parseText (depth + 1) s' {
                origin = "${origin}: Include ${path}";
                inherit text;
              };
            in
            if text == null || depth >= includeDepth then
              s' // { found = s'.found ++ [ (directive // { unreadable = path; }) ]; }
            else if strictIncludes && read.matches != s'.matches then
              read // { ambiguous = "${origin}: Include ${path}"; }
            else
              read;
        in
        if m == null then
          s
        else if keyword == "match" then
          s
          // {
            match = values;
            matches = s.matches + 1;
          }
        else if keyword == "include" then
          lib.foldl' include s values
        else if lib.elem keyword keySourceKeywords then
          s
          // {
            found = s.found ++ [ (directive // { repeated = s.seen ? ${scoped}; }) ];
            seen = s.seen // {
              ${scoped} = true;
            };
          }
        else
          s;
    in
    (lib.foldl' (parseText 0) {
      match = null;
      matches = 0;
      ambiguous = null;
      found = [ ];
      seen = { };
    } texts).found;

  # A value sshd resolves against the account's home: a relative path, `~`
  # or `%h`, or an absolute path under a home directory.
  homeSource =
    value:
    value != "none"
    && (
      !lib.hasPrefix "/" value
      || lib.any (home: lib.hasPrefix home value) [
        "/home/"
        "/root/"
        "/Users/"
        "/var/root/"
      ]
    );

  describeDirective =
    d:
    if d.unreadable != null then
      "${d.origin}: Include ${d.unreadable} names a file the configuration does not write"
      + lib.optionalString (d.match != null) " (in Match ${toString d.match})"
    else
      "${d.origin}: ${d.line}"
      + lib.optionalString (d.match != null) " (in Match ${toString d.match})"
      + lib.optionalString d.repeated " (repeated in its scope)"
      + lib.optionalString (
        d.ambiguous != null
      ) " (scope ambiguous: it follows ${d.ambiguous}, whose text opens a Match block)"
      + lib.optionalString (
        d.keyword == "authorizedkeysfile" && lib.any homeSource d.values
      ) " (a home source: ${toString (lib.filter homeSource d.values)})";

  # A directive the rules can judge: read, set once in a known scope.
  judgeable = d: d.unreadable == null && !d.repeated && d.ambiguous == null;

  # `none` turns a source off, outside any Match block.
  turnedOff = d: d.match == null && d.values == [ "none" ];

  # NixOS: every account reads the declared file alone, and an account the
  # host exempts reads its home file alone, inside a Match block of its own.
  # The exempt account is the one Gitea serves, whose keys Gitea writes.
  # `settings` render ahead of `extraConfig`, so they are read first.
  nixosStraySources =
    strictIncludes: hostConfig:
    let
      sshd = hostConfig.services.openssh;
      gitea = hostConfig.services.gitea or { };
      exempt = lib.optional (gitea.enable or false) gitea.user;
      exemptMatch =
        match:
        match != null
        && lib.length match == 2
        && lib.toLower (lib.head match) == "user"
        && lib.elem (lib.last match) exempt;
      settingsText = lib.concatStringsSep "\n" (
        lib.mapAttrsToList (key: value: "${key} ${toString value}") (
          lib.filterAttrs (key: value: value != null && lib.elem (lib.toLower key) keySourceKeywords) (
            sshd.settings or { }
          )
        )
      );
      declared =
        d:
        judgeable d
        && (
          turnedOff d
          ||
            d.keyword == "authorizedkeysfile"
            && (
              d.match == null && d.values == [ declaredKeysFile ]
              || exemptMatch d.match && d.values == [ homeKeysFile ]
            )
        );
    in
    lib.optional (
      sshd.authorizedKeysFiles != [ declaredKeysFile ]
    ) "services.openssh.authorizedKeysFiles: ${toString sshd.authorizedKeysFiles}"
    ++ lib.optional (
      sshd.authorizedKeysCommand != "none"
    ) "services.openssh.authorizedKeysCommand: ${sshd.authorizedKeysCommand}"
    ++ map describeDirective (
      lib.filter (d: !declared d) (
        keySourceDirectives strictIncludes (renderedEtc hostConfig) [
          {
            origin = "services.openssh.settings";
            text = settingsText;
          }
          {
            origin = "services.openssh.extraConfig";
            text = sshd.extraConfig or "";
          }
        ]
      )
    );

  # darwin: macOS's sshd_config includes /etc/ssh/sshd_config.d/* in name
  # order ahead of its own AuthorizedKeysFile .ssh/authorized_keys, and sshd
  # keeps the first value it reads. So a drop-in must set AuthorizedKeysFile
  # none outside any Match block, and the only command is nix-darwin's cat of
  # the declared files. srvos' darwin profile writes the former today.
  darwinStraySources =
    strictIncludes: hostConfig:
    let
      dropIns = lib.sort (a: b: a.target < b.target) (
        lib.filter (entry: entry.enable && lib.hasPrefix "ssh/sshd_config.d/" entry.target) (
          lib.attrValues hostConfig.environment.etc
        )
      );
      judged = lib.filter (entry: entry.text != null) dropIns;
      found = keySourceDirectives strictIncludes (renderedEtc hostConfig) (
        map (entry: {
          origin = "environment.etc.\"${entry.target}\"";
          inherit (entry) text;
        }) judged
      );
      globalNone = d: judgeable d && d.keyword == "authorizedkeysfile" && turnedOff d;
      declared =
        d:
        judgeable d
        && (
          turnedOff d
          ||
            d.keyword == "authorizedkeyscommand"
            && d.match == null
            && lib.concatStringsSep " " d.values == darwinKeysCommand
        );
    in
    map (entry: "environment.etc.\"${entry.target}\" has no text to judge") (
      lib.subtractLists judged dropIns
    )
    ++
      lib.optional (!lib.any globalNone found)
        "no file under /etc/ssh/sshd_config.d sets AuthorizedKeysFile none, so sshd reads macOS's AuthorizedKeysFile .ssh/authorized_keys"
    ++ map describeDirective (lib.filter (d: !declared d) found);

  # `strictIncludes` is false only for the fixtures' mutant of that rule.
  loginSources =
    {
      isDarwin,
      hostConfig,
      strictIncludes ? true,
    }:
    let
      users = hostConfig.users.users;
      initrd = if isDarwin then { enable = false; } else hostConfig.boot.initrd.network.ssh;
    in
    {
      keys =
        lib.concatLists (
          lib.mapAttrsToList (
            name: user:
            map (key: {
              source = "users.users.${name}";
              inherit key;
            }) (user.openssh.authorizedKeys.keys or [ ])
          ) users
        )
        ++ lib.optionals initrd.enable (
          map (key: {
            source = "boot.initrd.network.ssh";
            inherit key;
          }) initrd.authorizedKeys
        );
      # Every key source sshd would read besides the declared ones, so none
      # of its keys can be judged.
      unjudgeable =
        lib.concatLists (
          lib.mapAttrsToList (
            name: user:
            lib.optional (
              (user.openssh.authorizedKeys.keyFiles or [ ]) != [ ]
            ) "users.users.${name}.openssh.authorizedKeys.keyFiles"
          ) users
        )
        ++ (
          if isDarwin then
            darwinStraySources strictIncludes hostConfig
          else
            lib.optional (initrd.authorizedKeyFiles != [ ]) "boot.initrd.network.ssh.authorizedKeyFiles"
            ++ nixosStraySources strictIncludes hostConfig
        );
    };

  # The machine check's messages for loginSources' unjudgeable sources.
  keySourceFailuresWith =
    strictIncludes: name: isDarwin: hostConfig:
    map (source: "${name}: sshd reads keys from a source the repository does not declare: ${source}")
      (loginSources { inherit isDarwin hostConfig strictIncludes; }).unjudgeable;
  keySourceFailures = keySourceFailuresWith true;

  unauthorized =
    {
      isDarwin,
      hostConfig,
      signingKeys,
    }:
    let
      sources = loginSources { inherit isDarwin hostConfig; };
      banned = map keyMaterial signingKeys;
    in
    sources.unjudgeable == [ ]
    && !lib.any (source: lib.elem (keyMaterial source.key) banned) sources.keys;

  # The expected signers text is assembled here from `meta`, not by calling
  # `allowedSigners`, so a defect in the renderer is not reproduced in its expectation.
  homeSigningBound =
    {
      home,
      meta,
      program,
      keyPath,
    }:
    let
      jj = home.programs.jujutsu.settings.signing or { };
      line = options: key: "${meta.gitEmail} namespaces=\"git\"${options} ${key}\n";
      expectedSigners =
        lib.optionalString (meta.signingKey != null) (line "" meta.signingKey)
        + lib.concatMapStrings (
          retired: line '',valid-before="${retired.validBefore}"'' retired.key
        ) meta.retiredSigningKeys;
    in
    keyPath != null
    && (home.programs.git.signing.key or null) == keyPath
    && (home.programs.git.signing.format or null) == "ssh"
    && (home.programs.git.signing.signByDefault or false)
    && (jj.key or null) == keyPath
    && (jj.behavior or null) == "own"
    && (jj.backend or null) == "ssh"
    && (home.programs.git.settings.gpg.ssh.program or null) == program
    && (jj.backends.ssh.program or null) == program
    && (home.xdg.configFile."git/allowed_signers".text or null) == expectedSigners;

  # A home on a listed machine signs nothing: no git or jj signing key, no
  # signing by default, and no jj signing settings.
  homeUnsigned =
    home:
    (home.programs.git.signing.key or null) == null
    && (home.programs.git.signing.signByDefault or null) != true
    && (home.programs.jujutsu.settings.signing or { }) == { };

  personGenerator =
    { generator, owner }:
    generator != null
    && generator.share
    && generator.prompts == { }
    && generator.files.key.secret
    && generator.files.key.owner == owner
    && generator.files.key.mode == "0400"
    && !generator.files."key.pub".secret;

  workerSigningKey =
    {
      expected,
      ownerMeta,
      loginKeys,
      generator,
      person,
    }:
    ownerMeta.signingKey != null
    && expected.signingPublicKey == ownerMeta.signingKey
    && !lib.elem (keyMaterial expected.signingPublicKey) (map keyMaterial loginKeys)
    && generator.dependencies == [ (commitSigningGenerator person) ]
    && generator.prompts == { };

  # Machines a person's generated key is encrypted to, read from the committed vars tree.
  generatedFor =
    person:
    let
      dir =
        config.flake.lib.vars.path {
          generator = commitSigningGenerator person;
          file = "key";
        }
        + "/machines";
    in
    if builtins.pathExists dir then lib.attrNames (builtins.readDir dir) else [ ];

  # A person has no signing key exactly when they are on a legacy machine and no
  # machine outside the legacy list carries their generated key, so a null key
  # cannot spread beyond the list.
  signingKeyPresent =
    {
      signingKey,
      legacy,
      recipients,
    }:
    (signingKey == null)
    == (legacy && lib.all (machine: lib.elem machine commitSigningLegacyMachines) recipients);

  # A legacy machine stays listed only while it has no clan machine key.
  unenrolled = name: !builtins.pathExists (../../sops/machines + "/${name}");

  failures =
    name: hostConfig:
    let
      isDarwin = config.flake.lib.hosts.${name}.class == "darwin";
      legacy = lib.elem name commitSigningLegacyMachines;
      users = config.flake.users;
      secrets = hostConfig.vanixiets.secrets;
      workers = lib.attrValues (hostConfig.services.omnigent-host.workers or { });
      signing = lib.filter (worker: worker.credentials.signingKey.enable) workers;
      homes = lib.filterAttrs (account: _: users ? ${account}) (hostConfig.home-manager.users or { });
      homeOwner = lib.listToAttrs (
        map (account: lib.nameValuePair (accountOf account) account) (lib.attrNames homes)
      );
      persons = lib.unique (lib.attrNames homeOwner ++ map (worker: accountOf worker.owner) workers);
      generatorOf =
        person:
        if secrets ? ${commitSigningGenerator person} then
          secrets.${commitSigningGenerator person}.resolved
        else
          null;
      inherit (hostConfig.vanixiets.commitSigning) program;
      loginKeys = lib.concatMap (user: user.meta.sshKeys) (lib.attrValues users);
      keyPathOf = account: secrets.${commitSigningGenerator (accountOf account)}.files.key.path or null;
      cases = {
        signingKeyUnauthorized = unauthorized {
          inherit isDarwin hostConfig;
          signingKeys =
            lib.filter (key: key != null) (lib.mapAttrsToList (_: user: user.meta.signingKey) users)
            ++ map (worker: worker.credentials.expected.signingPublicKey) signing;
        };
        signingKeyPresence = lib.all (
          person:
          signingKeyPresent {
            inherit (users.${person}.meta) signingKey;
            inherit legacy;
            recipients = generatedFor person;
          }
        ) persons;
      }
      // (
        if legacy then
          {
            legacyNoGenerator =
              signing == [ ]
              && !lib.any (lib.hasSuffix "-commit-signing-key") (
                lib.attrNames (config.flake.lib.secretsBackend.generatorsOf hostConfig)
              );
            legacyUnenrolled = unenrolled name;
            legacyHomesUnsigned = lib.all (account: homeUnsigned homes.${account}) (lib.attrNames homes);
          }
        else
          {
            homeSigningBound = lib.all (
              account:
              homeSigningBound {
                home = homes.${account};
                meta = users.${account}.meta;
                inherit program;
                keyPath = keyPathOf account;
              }
            ) (lib.attrNames homes);
            personGenerator = lib.all (
              person:
              personGenerator {
                generator = generatorOf person;
                owner = homeOwner.${person} or "root";
              }
            ) persons;
            workerSigningKey = lib.all (
              worker:
              workerSigningKey {
                inherit (worker.credentials) expected;
                ownerMeta = users.${worker.owner}.meta;
                inherit loginKeys;
                generator = secrets.${worker.credentials.signingKey.generator}.resolved;
                person = accountOf worker.owner;
              }
            ) signing;
          }
      );
    in
    lib.attrNames (lib.filterAttrs (_: met: !met) cases) ++ keySourceFailures name isDarwin hostConfig;
in
{
  flake.lib = {
    inherit
      commitSigningGenerator
      commitSigningLegacyMachines
      allowedSigners
      agentFreeSshKeygen
      ;
    commitSigningObligations = {
      inherit
        keyMaterial
        loginSources
        keySourceFailures
        keySourceFailuresWith
        unauthorized
        homeSigningBound
        homeUnsigned
        personGenerator
        workerSigningKey
        signingKeyPresent
        unenrolled
        failures
        ;
    };
  };

  fleetObligations.commitSigningObligations.failures = failures;
}
