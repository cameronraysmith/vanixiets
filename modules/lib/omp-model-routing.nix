# flake.lib.ompModelRouting.problems { settings, watchdog, models, terms,
# requiredRoles }: the problems in an omp home's declared routing. The result
# is empty when all of the following hold:
#
# - no setting that names a model reaches a training provider, except:
#   - a list in backstopModels, with the model and at the place given there;
#   - the review role's own value;
#   - "@review" for the reviewer agent;
#   - task.perCallModelAllow while task.perCallModel is not off;
# - no such setting reaches a Fable model, which only a person picks, except
#   the model of an advisor declared off;
# - task.perCallModelAllow is not empty while task.perCallModel is not off;
# - no terms entry accepts a use beyond those exceptions;
# - of a session's errors, only a usage limit reaches a training provider's
#   entry;
# - the model of such an entry keys an empty list;
# - only the review role's exact value may key a non-empty list on a training
#   provider;
# - a zero-retention model carries its terms' routing block;
# - every required role has a list of its own;
# - unusable providers are disabled;
# - generate_image is off;
# - live.endpoint is an http URL on a host a local terms entry lists, with no
#   live.apiKey;
# - no endpoint the terms table cannot class is declared;
# - Stencil Spotlight is off, unless allowSpotlight is set: models.noSpotlight
#   true, spotlight.experiment.enabled false, both compaction method orders
#   declared without spotlight, and no models.yml provider named stencil.
#
# It does not judge two other ways to such an entry. retry.usageAwareFallback
# reaches it before a turn, at the reserve. omp's background requests (memory
# extraction, titles, side requests, completion()) reach it after any error,
# whatever retry.fallbackOn says.
#
# The function reads modelRoles, retry.fallbackChains, task.agentModelOverrides,
# task.agentPrewalk/agentPrewalkAuto/agentAdvisor, task.perCallModelAllow,
# prewalk.*, edit.magic.model, sharpshooter.model, find.verifyModel,
# modelPresets, watchdog advisors, models.yml's per-model targets and
# remoteCompaction, spotlight, compaction and mnemopi. It judges the
# declaration, not a repository's config.
{ lib, ... }:
let
  inherit (lib)
    concatLists
    concatMap
    elem
    filter
    hasPrefix
    head
    imap0
    length
    mapAttrsToList
    optional
    optionals
    splitString
    subtractLists
    unique
    ;

  # The lists that may hold a training provider's model, each with that model.
  # The chat roles and the list keyed by the Fable model have Neon, and the
  # small roles have Helium. It stands after every entry on another provider
  # than the omp pass (stencil), and before every entry on the pass.
  chatBackstopLists = [
    "default"
    "plan"
    "task"
    "vision"
    "scout"
    "slow"
    "advisor"
    "anthropic/claude-fable-5-2"
  ];
  smallBackstopLists = [
    "smol"
    "commit"
    "tiny"
    "memory"
    "widget"
  ];
  backstopModels =
    lib.genAttrs chatBackstopLists (_: "gemini-4-neon")
    // lib.genAttrs smallBackstopLists (_: "gemini-helium");
  # The exceptions a training provider's acceptedUses may name. They are those
  # entries, the review role's own value, the reviewer agent's "@review" and
  # the per-call allow list. omp's per-call model choice needs the review
  # role's value, because it grants only a model that a role is set to. A
  # selector written elsewhere, "@review" included, is no exception. Any other
  # accepted use is undeclared.
  permittedExceptions =
    map (key: "retry.fallbackChains.${key}[backstop]") (lib.attrNames backstopModels)
    ++ [
      "modelRoles.review"
      "task.agentModelOverrides.reviewer"
      "task.perCallModelAllow"
    ];

  # Fable has a small weekly cap of its own, so only a person picks it, in any
  # version and through any provider.
  isHandPicked = lib.hasInfix "fable";

  # omp's KIND_ROLE_IDS (modes/view-model/overlays/model-browser.ts): these
  # never inherit default's list and need none of their own.
  kindRoles = [
    "image"
    "web"
    "speech"
    "dictation"
    "judge"
  ];
  # omp's MODEL_ROLE_IDS: an unset built-in role takes a catalog default.
  builtinRoles = [
    "default"
    "smol"
    "slow"
    "vision"
    "plan"
    "commit"
    "tiny"
    "memory"
    "task"
    "advisor"
    "widget"
  ]
  ++ kindRoles;

  # The roles every omp home sets, scout being a custom role and judge a kind
  # role.
  requiredRoles = [
    "default"
    "plan"
    "task"
    "vision"
    "slow"
    "advisor"
    "smol"
    "commit"
    "tiny"
    "memory"
    "widget"
    "scout"
    "judge"
  ];

  # A setting holds one selector, a comma-separated list, or a list of them.
  patternsOf =
    value:
    filter (p: p != "") (
      map lib.trim (concatMap (splitString ",") (if builtins.isList value then value else [ value ]))
    );

  # "@role", "@role:level" or the legacy "pi/role"; null for anything else.
  roleOf =
    selector:
    if hasPrefix "@" selector then
      head (splitString ":" (lib.removePrefix "@" selector))
    else if hasPrefix "pi/" selector then
      head (splitString ":" (lib.removePrefix "pi/" selector))
    else
      null;

  # The settings that turn Spotlight on or off, which the omp home module also
  # writes to the PI_CONFIG_FILES overlay.
  spotlightPaths = [
    [
      "models"
      "noSpotlight"
    ]
    [
      "spotlight"
      "experiment"
      "enabled"
    ]
    [
      "compaction"
      "methodOrder"
    ]
    [
      "compaction"
      "idleMethodOrder"
    ]
  ];
  spotlightSettingsOf =
    settings:
    lib.foldl' lib.recursiveUpdate { } (
      map (
        path:
        lib.optionalAttrs (lib.hasAttrByPath path settings) (
          lib.setAttrByPath path (lib.getAttrFromPath path settings)
        )
      ) spotlightPaths
    );

  problems =
    {
      settings,
      watchdog ? { },
      models,
      terms,
      requiredRoles,
      # Set by a home that walks its lists on any error (the Omnigent
      # workers): retry.fallbackOn may then be "any" while a list holds a
      # training entry.
      allowTrainingFallbackOnAnyError ? false,
      # Set by the interactive homes: session content may then go to Stencil
      # Spotlight, at its default endpoint only (spotlight.url stays refused).
      allowSpotlight ? false,
    }:
    let
      roles = settings.modelRoles or { };
      chains = settings.retry.fallbackChains or { };
      disabled = settings.disabledProviders or [ ];
      overrides = settings.task.agentModelOverrides or { };
      perCallModel = settings.task.perCallModel or "off";
      perCallAllow = settings.task.perCallModelAllow or [ ];

      classOf =
        provider: model:
        let
          entry = terms.${provider} or null;
        in
        if entry == null then
          null
        else if entry ? models && !(elem model entry.models) then
          null
        else
          entry.class;

      # The literal provider/model selectors one selector reaches, following
      # @role through the roles `within` (modelRoles, or a preset's roles,
      # which replace modelRoles whole when the preset is switched in). Each
      # result is { selector, provider, model } or { error }.
      resolveIn =
        within: visited: selector:
        let
          role = roleOf selector;
          parts = splitString "/" (head (splitString ":" selector));
        in
        if role != null then
          if elem role visited then
            [ { error = "${selector} is a cycle of role references"; } ]
          else if within ? ${role} then
            concatMap (resolveIn within (visited ++ [ role ])) (patternsOf within.${role})
          else
            [
              {
                error =
                  if elem role builtinRoles then
                    "${selector} names the unset role ${role}, which takes a catalog default this check cannot see"
                  else
                    "${selector} names no role, so omp reads it as a literal model id";
              }
            ]
        else if length parts < 2 then
          [ { error = "${selector} is not a provider/model selector"; } ]
        else
          [
            {
              inherit selector;
              provider = head parts;
              model = lib.concatStringsSep "/" (lib.tail parts);
            }
          ];
      resolve = resolveIn roles;

      # A site is where a selector is declared; its tag names the exception
      # that site would be, so an exception is judged by where the selector
      # is written, not by the role it goes through.
      judgeSite =
        {
          site,
          selector,
          tag ? null,
          within ? roles,
          handPicked ? false,
        }:
        concatMap (
          r:
          if r ? error then
            [ "${site}: ${r.error}" ]
          else
            let
              class = classOf r.provider r.model;
              accepted =
                tag != null && elem tag permittedExceptions && elem tag (terms.${r.provider}.acceptedUses or [ ]);
            in
            if !handPicked && isHandPicked r.model then
              [ "${site}: ${r.selector} is Fable, which only a person picks" ]
            else if class == null then
              [ "${site}: ${r.selector} is on a provider or model the terms table does not class" ]
            else if class == "not-used" then
              [ "${site}: ${r.selector} is on ${r.provider}, which is classed not-used" ]
            else if class == "local" then
              [
                "${site}: ${r.selector} is on ${r.provider}, which is classed local and serves only live.endpoint"
              ]
            else if class == "training" && !accepted then
              [
                "${site}: ${r.selector} reaches the training provider ${r.provider} outside the declared exceptions"
              ]
            else if
              class == "not-training-zdr-pinned"
              &&
                (models.providers.${r.provider}.modelOverrides.${r.model}.compat.extraBody.provider or null)
                != terms.${r.provider}.routing
            then
              [
                "${site}: ${r.selector} needs models.providers.${r.provider}.modelOverrides.\"${r.model}\".compat.extraBody.provider = ${
                  builtins.toJSON terms.${r.provider}.routing
                } exactly"
              ]
            else
              [ ]
        ) (resolveIn within [ ] selector);

      roleSites = concatLists (
        mapAttrsToList (
          role: value:
          map (selector: {
            site = "modelRoles.${role}";
            inherit selector;
            tag = "modelRoles.${role}";
          }) (patternsOf value)
        ) roles
      );

      chainSites = concatLists (
        mapAttrsToList (
          key: list:
          let
            entries = patternsOf list;
            reached = map (resolve [ ]) entries;
            onPass = r: (r.provider or null) == "stencil";
            onTraining = r: !(r ? error) && classOf r.provider r.model == "training";
            # A home that walks its lists on any error keeps training
            # providers out of the small roles' lists.
            mayHoldBackstop =
              backstopModels ? ${key} && (elem key chatBackstopLists || !allowTrainingFallbackOnAnyError);
            isBackstop =
              i:
              mayHoldBackstop
              && lib.all (r: (r.model or null) == backstopModels.${key}) (lib.elemAt reached i)
              && !(lib.any (lib.any (r: onPass r || onTraining r)) (lib.take i reached))
              && lib.all (lib.all onPass) (lib.drop (i + 1) reached);
          in
          imap0 (i: selector: {
            site = "retry.fallbackChains.${key}[${toString i}]";
            inherit selector;
            tag = if isBackstop i then "retry.fallbackChains.${key}[backstop]" else null;
          }) entries
        ) chains
      );

      overrideSites = concatLists (
        mapAttrsToList (
          agent: value:
          map (selector: {
            site = "task.agentModelOverrides.${agent}";
            inherit selector;
            tag =
              if agent == "reviewer" && selector == "@review" then "task.agentModelOverrides.reviewer" else null;
          }) (patternsOf value)
        ) overrides
      );

      advisorSites = concatLists (
        imap0 (
          i: advisor:
          map (selector: {
            site = "watchdog.advisors[${toString i}](${advisor.name or "unnamed"}).model";
            inherit selector;
            handPicked = !(advisor.enabled or true);
          }) (patternsOf (advisor.model or [ ]))
        ) (watchdog.advisors or [ ])
      );

      # The allow list is read only while per-call model choice is on, and
      # its tag is the exception the terms table may accept.
      perCallOn = perCallModel != "off";
      perCallSites = optionals perCallOn (
        map (selector: {
          site = "task.perCallModelAllow";
          inherit selector;
          tag = "task.perCallModelAllow";
        }) perCallAllow
      );

      # The settings below hold one selector each, read from omp's settings
      # registrations at the omp version the flake pins, which type them as
      # plain strings or string records, so this list is kept by hand. Unset,
      # each falls back to a role, which roleSites already judges.
      settingSites = concatLists (
        map
          (
            path:
            map (selector: {
              site = lib.concatStringsSep "." path;
              inherit selector;
            }) (patternsOf (lib.attrByPath path [ ] settings))
          )
          [
            [
              "prewalk"
              "from"
            ]
            [
              "prewalk"
              "into"
            ]
            [
              "edit"
              "magic"
              "model"
            ]
            [
              "sharpshooter"
              "model"
            ]
            [
              "find"
              "verifyModel"
            ]
          ]
      );

      # "@initial" hands an escalated task back to the model it started on.
      autoTargetSites = map (selector: {
        site = "prewalk.autoTarget";
        inherit selector;
      }) (filter (s: s != "@initial") (patternsOf (settings.prewalk.autoTarget or [ ])));

      # Agent name to "on", "off", "true", "false" (any case), which name no
      # model, or a model pattern.
      agentRecordSites =
        concatMap
          (
            key:
            concatLists (
              mapAttrsToList (
                agent: value:
                optionals
                  (
                    builtins.isString value
                    && !(elem (lib.toLower (lib.trim value)) [
                      "on"
                      "off"
                      "true"
                      "false"
                    ])
                  )
                  (
                    map (selector: {
                      site = "task.${key}.${agent}";
                      inherit selector;
                    }) (patternsOf value)
                  )
              ) (settings.task.${key} or { })
            )
          )
          [
            "agentPrewalk"
            "agentPrewalkAuto"
            "agentAdvisor"
          ];

      presetSites = concatLists (
        mapAttrsToList (
          name: preset:
          let
            within = preset.modelRoles or { };
          in
          concatLists (
            mapAttrsToList (
              role: value:
              map (selector: {
                site = "modelPresets.${name}.modelRoles.${role}";
                inherit selector within;
              }) (patternsOf value)
            ) within
          )
        ) (settings.modelPresets or { })
      );

      # models.yml's per-model targets take a provider/id or an id on the
      # model's own provider, never a role. A target whose first segment is
      # not a provider of the terms table is read on the model's own
      # provider, where an unknown id is unclassified and so a problem.
      providers = models.providers or { };
      targetFields = [
        "compactionModel"
        "contextPromotionTarget"
      ];
      targetSelector =
        provider: target:
        let
          t = lib.trim target;
        in
        if !(hasPrefix "@" t) && terms ? ${head (splitString "/" t)} then t else "${provider}/${t}";
      targetSitesOf =
        provider: prefix: entry:
        concatMap (
          field:
          optional (entry ? ${field}) {
            site = "${prefix}.${field}";
            selector = targetSelector provider entry.${field};
          }
        ) targetFields;
      modelsYmlSites = concatLists (
        mapAttrsToList (
          provider: p:
          concatLists (
            imap0 (
              i: m:
              targetSitesOf provider "models.providers.${provider}.models[${toString i}](${m.id or "unnamed"})" m
            ) (p.models or [ ])
          )
          ++ concatLists (
            mapAttrsToList (
              id: o: targetSitesOf provider "models.providers.${provider}.modelOverrides.\"${id}\"" o
            ) (p.modelOverrides or { })
          )
        ) providers
      );

      siteProblems = concatMap judgeSite (
        roleSites
        ++ chainSites
        ++ overrideSites
        ++ advisorSites
        ++ perCallSites
        ++ settingSites
        ++ autoTargetSites
        ++ agentRecordSites
        ++ presetSites
        ++ modelsYmlSites
      );

      # A list keyed by a model or provider wildcard (`provider/model`,
      # `provider/*`) whose provider is training must be empty, and so must
      # the list of a role that resolves to one. A session started on that
      # provider then goes no further. The exception is the list keyed by the
      # review role's exact value, level included. Its entries are judged like
      # any other list's, so they reach no training provider.
      trainingKeyProblems = concatLists (
        mapAttrsToList (
          key: list:
          let
            isModelKey = lib.hasInfix "/" key;
            keyProvider = head (splitString "/" key);
            keyModel = lib.concatStringsSep "/" (lib.tail (splitString "/" key));
            roleReachesTraining =
              !isModelKey
              && roles ? ${key}
              && lib.any (r: !(r ? error) && classOf r.provider r.model == "training") (resolve [ ] "@${key}");
            keyIsTraining = isModelKey && classOf keyProvider (lib.removeSuffix "/*" keyModel) == "training";
            keyProviderIsTraining = isModelKey && (terms.${keyProvider}.class or null) == "training";
            keyIsReviewValue = isModelKey && lib.hasInfix ":" key && key == (roles.review or null);
          in
          optional (
            (keyIsTraining || keyProviderIsTraining || roleReachesTraining)
            && !keyIsReviewValue
            && patternsOf list != [ ]
          ) "retry.fallbackChains.${key}: the list of a training provider's model or role must be empty"
        ) chains
      );

      # A training model a fallback list reaches keys a list of its own, which
      # the rule above holds empty: that empty list is what stops a session
      # on the model from falling back further.
      trainingTargets = unique (
        concatMap (
          s:
          map (r: "${r.provider}/${r.model}") (
            filter (r: !(r ? error) && classOf r.provider r.model == "training") (resolve [ ] s.selector)
          )
        ) chainSites
      );
      missingKeyProblems = map (
        key:
        "retry.fallbackChains.\"${key}\": must be declared empty while a fallback list holds an entry on ${key}, so a session on it falls back no further"
      ) (filter (key: !(chains ? ${key})) trainingTargets);

      extraExceptionProblems = concatLists (
        mapAttrsToList (
          provider: entry:
          map (
            use:
            "terms.${provider}.acceptedUses: ${use} is an exception beyond the declared ${lib.concatStringsSep ", " permittedExceptions}"
          ) (subtractLists permittedExceptions (entry.acceptedUses or [ ]))
        ) terms
      );

      unsetRoleProblems = map (role: "modelRoles.${role}: a role of the table is unset") (
        filter (role: !(roles ? ${role})) requiredRoles
      );

      # omp gives a chat role with no list of its own a copy of default's,
      # and a kind role with none the catalog's list.
      chatRoles = filter (role: role != "default" && !(elem role kindRoles)) (
        unique (requiredRoles ++ lib.attrNames roles)
      );
      ownListProblems =
        map (
          role:
          "retry.fallbackChains.${role}: the chat role ${role} has no list of its own, so it inherits default's"
        ) (filter (role: !(chains ? ${role})) chatRoles)
        ++ map (
          role:
          "retry.fallbackChains.${role}: the kind role ${role} has no list of its own, so omp takes the catalog's"
        ) (filter (role: elem role kindRoles && !(chains ? ${role})) requiredRoles);

      perCallProblems =
        optional (perCallOn && perCallAllow == [ ])
          "task.perCallModel: ${perCallModel} with an empty task.perCallModelAllow admits every routed model, a training one included";

      # A provider no declared use may reach is disabled, so a selector that
      # names it is refused instead of resolving.
      mustBeDisabled = lib.attrNames (
        lib.filterAttrs (
          _: entry:
          entry.class == "not-used" || (entry.class == "training" && (entry.acceptedUses or [ ]) == [ ])
        ) terms
      );
      disabledProblems = map (p: "disabledProviders: ${p} is missing") (
        filter (p: !(elem p disabled)) mustBeDisabled
      );

      generateImageProblems = optional (
        (settings.generate_image.enabled or null) != false
      ) "generate_image.enabled: must be declared false";

      reachesTraining =
        selector:
        lib.any (r: !(r ? error) && classOf r.provider r.model == "training") (resolve [ ] selector);

      # Of errors in a session, only a usage limit reaches a list entry on a
      # training provider. Other errors retry on the same model, and a usage
      # limit walks the list instead of waiting for its reset.
      fallbackGateProblems = optionals (lib.any (s: reachesTraining s.selector) chainSites) (
        optional (!allowTrainingFallbackOnAnyError && (settings.retry.fallbackOn or null) != "usage-limit")
          "retry.fallbackOn: must be usage-limit while a fallback list holds an entry on a training provider"
        ++
          optional ((settings.retry.waitForUsageReset or null) != false)
            "retry.waitForUsageReset: must be declared false while a fallback list holds an entry on a training provider"
      );

      # /live signals Codex with any stored sign-in unless live.endpoint is
      # set, and omp has no setting that turns /live off, so every home
      # points it at a host a local entry of the terms table lists.
      live = settings.live or { };
      localHosts = concatLists (
        mapAttrsToList (_: entry: optionals ((entry.class or null) == "local") (entry.hosts or [ ])) terms
      );
      endpoint = live.endpoint or "";
      endpointParts = builtins.match "([a-z]+)://(\\[[^]]*]|[^/:?#]*)(:[0-9]+)?([/?#].*)?" endpoint;
      endpointHost = builtins.elemAt endpointParts 1;
      liveProblems =
        (
          if endpoint == "" then
            [ "live.endpoint: unset, so /live signals Codex with any stored sign-in" ]
          else if endpointParts == null then
            [ "live.endpoint: ${endpoint} is not a URL" ]
          else if !(elem endpointHost localHosts) then
            [
              "live.endpoint: ${endpoint} is on ${endpointHost}, which no local entry of the terms table lists"
            ]
          else
            optional (head endpointParts != "http") "live.endpoint: ${endpoint} is not http"
        )
        ++ optional (
          live ? apiKey
        ) "live.apiKey: declared, but /live reaches only a local endpoint, which takes no key";

      # Endpoints that take session content outside any provider, so no
      # terms entry classes them and none may be declared.
      unclassed = "an endpoint no entry of the terms table classes";
      spotlight = settings.spotlight or { };
      mnemopi = settings.mnemopi or { };
      remoteCompactionUrls = [
        "endpoint"
        "v2Endpoint"
        "streamingEndpoint"
      ];
      remoteCompactionProblemsOf =
        prefix: entry:
        concatMap (
          field:
          optional (entry ? remoteCompaction.${field})
            "${prefix}.remoteCompaction.${field}: ${entry.remoteCompaction.${field}} is ${unclassed}"
        ) remoteCompactionUrls;
      endpointProblems =
        optional (spotlight ? url) "spotlight.url: ${spotlight.url} is ${unclassed}"
        ++
          optional ((mnemopi.llmMode or null) == "remote")
            "mnemopi.llmMode: remote sends memory extraction to mnemopi.llmBaseUrl${
              lib.optionalString (mnemopi ? llmBaseUrl) " (${mnemopi.llmBaseUrl})"
            }, ${unclassed}"
        ++ optional (
          mnemopi ? embeddingApiUrl
        ) "mnemopi.embeddingApiUrl: ${mnemopi.embeddingApiUrl} is ${unclassed}"
        ++ concatLists (
          mapAttrsToList (
            provider: p:
            remoteCompactionProblemsOf "models.providers.${provider}" p
            ++ concatLists (
              imap0 (
                i: m:
                remoteCompactionProblemsOf "models.providers.${provider}.models[${toString i}](${m.id or "unnamed"})" m
              ) (p.models or [ ])
            )
            ++ concatLists (
              mapAttrsToList (
                id: o: remoteCompactionProblemsOf "models.providers.${provider}.modelOverrides.\"${id}\"" o
              ) (p.modelOverrides or { })
            )
          ) providers
        );

      # Without allowSpotlight, Spotlight is off on every path that can send
      # it session content.
      # spotlightAllowed (src/spotlight/access.ts) gates compaction, find
      # ranking, shaping and omp spot, except for a session on provider
      # stencil. The compaction defaults name spotlight
      # (src/session/compaction/registry.ts), and the experiment switch
      # gates find ranking and shaping (src/spotlight/session.ts).
      methodOrderProblems =
        key:
        let
          order = settings.compaction.${key} or null;
        in
        if order == null then
          [ "compaction.${key}: unset, so omp's default, which names spotlight, applies" ]
        else
          optional (elem "spotlight" order) "compaction.${key}: names spotlight, which ranks session content with Stencil Spotlight";
      spotlightProblems = optionals (!allowSpotlight) (
        optional ((settings.models.noSpotlight or null) != true)
          "models.noSpotlight: must be declared true, or compaction, find ranking and omp spot send session content to Stencil Spotlight under any Stencil credential"
        ++
          optional ((spotlight.experiment.enabled or null) != false)
            "spotlight.experiment.enabled: must be declared false, or find ranking and tool-output shaping send session content to Stencil Spotlight"
        ++ methodOrderProblems "methodOrder"
        ++ methodOrderProblems "idleMethodOrder"
        ++
          optional (providers ? stencil)
            "models.providers.stencil: a session on provider stencil may call Stencil Spotlight whatever models.noSpotlight says"
      );
    in
    unique (
      siteProblems
      ++ trainingKeyProblems
      ++ missingKeyProblems
      ++ extraExceptionProblems
      ++ unsetRoleProblems
      ++ ownListProblems
      ++ perCallProblems
      ++ disabledProblems
      ++ generateImageProblems
      ++ fallbackGateProblems
      ++ liveProblems
      ++ endpointProblems
      ++ spotlightProblems
    );
in
{
  flake.lib.ompModelRouting = {
    inherit
      problems
      backstopModels
      permittedExceptions
      kindRoles
      builtinRoles
      requiredRoles
      spotlightSettingsOf
      ;
  };
}
