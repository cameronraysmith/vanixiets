# The judge every machine check asserts for each attachment with a zenBrowser
# opt-in. It requires:
# - zen-browser imported by the home;
# - the baseline add-ons kept;
# - each baseline pref decided only by the baseline, the person's record or
#   the pair's overrides;
# - the updater off;
# - on a Mac no Zen package and no profiles.ini from the home, elsewhere the
#   zen-beta package;
# - the default profile at the attachment's profilePath;
# - no identity, sync or credential pref.
#
# A pref's deciders are its highest-priority definitions in
# vanixiets.zenBrowser.settingsDefinitions; the pair's are those from the
# _file of a module its overrides merged.
{ config, lib, ... }:
let
  inherit (config.flake.lib)
    accountOf
    zenBrowserBaseline
    zenBrowserProfile
    zenBrowserRefusedPref
    ;

  # A setting's value with its priority, or null when a false mkIf hides it.
  unwrap =
    v:
    let
      kind = if lib.isAttrs v then v._type or null else null;
    in
    if kind == "if" then
      (if v.condition then unwrap v.content else null)
    else if kind == "override" then
      let
        inner = unwrap v.content;
      in
      if inner == null then null else inner // { inherit (v) priority; }
    else
      {
        priority = lib.modules.defaultOverridePriority;
        value = v;
      };

  # The attribute sets a settings definition contributes, each with the
  # priority its set-level wrappers give it: a mkIf, mkForce or mkMerge
  # around the whole set decides as much as one around a key.
  setsOf =
    file: priority: v:
    let
      kind = if lib.isAttrs v then v._type or null else null;
    in
    if kind == "merge" then
      lib.concatMap (setsOf file priority) v.contents
    else if kind == "if" then
      (if v.condition then setsOf file priority v.content else [ ])
    else if kind == "override" then
      setsOf file v.priority v.content
    else
      [
        {
          inherit file priority;
          value = v;
        }
      ];

  failures =
    name: hostConfig:
    let
      isDarwin = hostConfig.nixpkgs.hostPlatform.isDarwin;
      attachments = lib.filterAttrs (
        _: a: (a.zenBrowser or null) != null
      ) hostConfig.home-manager-integration.attachments;

      perAccount =
        account: attachment:
        let
          where = "${name}: ${account}'s Zen profile";
          home = hostConfig.home-manager.users.${account} or { };
          cfg = home.programs.zen-browser;
          settings = cfg.profiles.default.settings;
          baselinePrefs =
            zenBrowserBaseline.settings // lib.optionalAttrs isDarwin zenBrowserBaseline.darwinSettings;
          own = (zenBrowserProfile config.flake.users.${accountOf account}.zenBrowser).settings;
          pairFiles = map (m: m._file or null) (attachment.overrides.imports or [ ]);
          definitions = home.vanixiets.zenBrowser.settingsDefinitions;
          # Only the sets at the highest set-level priority take part, as in
          # the module system's own merge.
          sets = lib.concatMap (d: setsOf d.file lib.modules.defaultOverridePriority d.value) definitions;
          setPriorities = map (s: s.priority) sets;
          deciding = lib.filter (
            s: s.priority == lib.foldl' lib.min (lib.head setPriorities) setPriorities
          ) sets;

          deciders =
            pref:
            let
              found = lib.filter (d: d.set != null) (
                map (s: {
                  inherit (s) file;
                  set = if s.value ? ${pref} then unwrap s.value.${pref} else null;
                }) deciding
              );
              priorities = map (d: d.set.priority) found;
              top = lib.foldl' lib.min (lib.head priorities) priorities;
            in
            lib.filter (d: d.set.priority == top) found;
          accepted =
            pref: d:
            lib.elem d.file pairFiles
            || (
              lib.hasInfix "/modules/home/zen-browser/" d.file
              && (
                (d.set.priority == 1000 && d.set.value == baselinePrefs.${pref})
                || (d.set.priority == 900 && own ? ${pref} && d.set.value == own.${pref})
              )
            );
          drifted = lib.filter (
            pref:
            let
              ds = deciders pref;
            in
            ds == [ ] || !(lib.all (accepted pref) ds)
          ) (lib.attrNames baselinePrefs);

          missingAddons = lib.filter (id: (cfg.policies.ExtensionSettings.${id} or null) == null) (
            lib.attrNames zenBrowserBaseline.policies.ExtensionSettings
          );
          profilesIni = home.home.file."${cfg.configPath}/profiles.ini" or null;
          refused = lib.filter zenBrowserRefusedPref (lib.attrNames settings);
        in
        if !(home ? vanixiets.zenBrowser) then
          [
            "${where}: the home does not import zen-browser (no vanixiets.zenBrowser); an attachment's zenBrowser selects it through flake.attachmentFieldParts"
          ]
        else
          lib.optional (missingAddons != [ ])
            "${where}: baseline add-on ${lib.concatStringsSep ", " missingAddons} is missing from policies.ExtensionSettings"
          ++
            lib.optional (drifted != [ ])
              "${where}: baseline pref ${lib.concatStringsSep ", " drifted} is decided by neither the baseline, the person's record nor the pair's overrides"
          ++ lib.optional (
            (cfg.policies.DisableAppUpdate or null) != true
          ) "${where}: policies.DisableAppUpdate is not true"
          ++ lib.optional (
            isDarwin && (settings."app.update.auto" or null) != false
          ) "${where}: app.update.auto is not false on a Mac"
          ++ lib.optional (
            isDarwin && cfg.finalPackage != null
          ) "${where}: the home installs a Zen package on a Mac, where the zen cask is the application"
          ++
            lib.optional (isDarwin && profilesIni != null && profilesIni.enable)
              "${where}: the home writes profiles.ini on a Mac, where Zen selects its profile through installs.ini"
          ++ lib.optional (
            !isDarwin && (cfg.finalPackage == null || lib.getName cfg.finalPackage != "zen-beta")
          ) "${where}: the home's Zen package is not zen-beta"
          ++
            lib.optional (cfg.profiles.default.path != attachment.zenBrowser.profilePath)
              "${where}: profiles.default.path is ${builtins.toJSON cfg.profiles.default.path}, not the attachment's profilePath ${builtins.toJSON attachment.zenBrowser.profilePath}"
          ++ lib.optional (
            refused != [ ]
          ) "${where}: pref ${lib.concatStringsSep ", " refused} is an identity, sync or credential pref";
    in
    lib.concatLists (lib.mapAttrsToList perAccount attachments);
in
{
  flake.lib.zenBrowserObligations = {
    inherit failures;
  };

  fleetObligations.zenBrowserObligations = {
    classes = [
      "nixos"
      "darwin"
    ];
    inherit failures;
  };
}
