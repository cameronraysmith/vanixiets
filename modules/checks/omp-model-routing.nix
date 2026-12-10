# checks.x86_64-linux.omp-model-routing: flake.lib.ompModelRouting.problems
# finds no problem in literal declarations of a workstation home, a worker
# home and a home with the neonreview role, and exactly the problems each
# mutant targets. An expected problem the judge does not raise is added to
# its messages, so a mutant that raises another problem fails its count.
# The fixtures are literals and the terms table is the real one; they do not
# depend on the build system, so the check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      routing = self.lib.ompModelRouting;
      terms = self.lib.providerTerms;

      opus = "anthropic/claude-opus-5-5";
      fable = "anthropic/claude-fable-5-2";
      sonnet = "anthropic/claude-sonnet-5-5";
      haiku = "anthropic/claude-haiku-5-5";
      neon = "google-ai-ultra/gemini-4-neon:high";

      settings = {
        modelRoles = {
          default = "${opus}:medium";
          plan = "${opus}:medium";
          task = "${opus}:medium";
          vision = "${opus}:medium";
          slow = "${fable}:high";
          advisor = "${fable}:high";
          smol = "${sonnet}:medium";
          commit = "${sonnet}:medium";
          tiny = "${haiku}:medium";
          memory = "${haiku}:medium";
          widget = "${sonnet}:medium";
          scout = "${opus}:medium";
          judge = "openrouter/typesafe/jev-1.14";
        };
        task = {
          agentModelOverrides.scout = "@scout";
          perCallModel = "off";
        };
        retry = {
          fallbackOn = "usage-limit";
          rateLimitWalksChain = true;
          waitForUsageReset = false;
          fallbackChains = {
            default = [
              "${fable}:medium"
              neon
            ];
            plan = [ "${fable}:medium" ];
            task = [ "${fable}:medium" ];
            vision = [ "${fable}:medium" ];
            slow = [ "${opus}:high" ];
            advisor = [ "${opus}:high" ];
            smol = [ "${opus}:medium" ];
            commit = [ "${haiku}:medium" ];
            tiny = [ "${sonnet}:medium" ];
            memory = [ "${sonnet}:medium" ];
            widget = [ "${haiku}:medium" ];
            scout = [ "${fable}:medium" ];
            "google-ai-ultra/gemini-4-neon" = [ ];
            judge = [ ];
          };
        };
        disabledProviders = [
          "antigravity-cli"
          "openai-codex"
        ];
        generate_image.enabled = false;
      };

      watchdog.advisors = [
        {
          name = "Watchdog";
          model = "${fable}:xhigh";
        }
        {
          name = "Fable";
          model = "${fable}:xhigh";
          enabled = false;
        }
      ];

      models.providers.openrouter.modelOverrides."typesafe/jev-1.14".compat.extraBody.provider = {
        only = [ "typesafe" ];
        allow_fallbacks = false;
        data_collection = "deny";
        zdr = true;
      };

      workstation = {
        inherit
          settings
          watchdog
          models
          terms
          ;
        inherit (routing) requiredRoles;
      };
      worker = lib.recursiveUpdate workstation {
        settings.retry.fallbackOn = "any";
        settings.retry.fallbackChains.default = [ "${fable}:medium" ];
      };
      withNeonreview = lib.recursiveUpdate workstation {
        settings.modelRoles.neonreview = neon;
        settings.retry.fallbackChains.neonreview = [ ];
      };

      setIn =
        path: value: data:
        lib.recursiveUpdate data (lib.setAttrByPath path value);
      pinPath = [
        "models"
        "providers"
        "openrouter"
        "modelOverrides"
        "typesafe/jev-1.14"
        "compat"
        "extraBody"
        "provider"
      ];
      judgePin = "modelRoles.judge: openrouter/typesafe/jev-1.14 needs models.providers.openrouter.modelOverrides";
      dropIn =
        path: name:
        lib.updateManyAttrsByPath [
          {
            inherit path;
            update = old: removeAttrs old [ name ];
          }
        ];

      control = data: {
        inherit data;
        expect = [ ];
      };
      mutant = base: mutate: expect: {
        data = mutate base;
        expect = lib.toList expect;
      };

      cases = lib.mapAttrs (_: c: c // { problems = lib.length c.expect; }) {
        control-workstation = control workstation;
        control-worker = control worker;
        control-neonreview = control withNeonreview;

        plan-list-reaches-neon =
          mutant workstation (setIn [ "settings" "retry" "fallbackChains" "plan" ] [ neon ])
            "retry.fallbackChains.plan[0]: ${neon} reaches the training provider google-ai-ultra outside the declared exceptions";
        neon-not-last-in-default = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" "default" ]
          [
            neon
            "${fable}:medium"
          ]
        ) "retry.fallbackChains.default[0]: ${neon} reaches the training provider";
        default-last-on-unaccepted-training-provider =
          mutant workstation
            (setIn
              [ "settings" "retry" "fallbackChains" "default" ]
              [
                "${fable}:medium"
                "antigravity-cli/gemini-4-neon:high"
              ]
            )
            "retry.fallbackChains.default[1]: antigravity-cli/gemini-4-neon:high reaches the training provider antigravity-cli";
        judge-pin-missing = mutant workstation (d: d // { models = { }; }) judgePin;
        judge-pin-zdr-off = mutant workstation (setIn (pinPath ++ [ "zdr" ]) false) judgePin;
        judge-role-unset = mutant workstation (dropIn [
          "settings"
          "modelRoles"
        ] "judge") "modelRoles.judge: a role of the table is unset";
        judge-list-dropped = mutant workstation (dropIn [
          "settings"
          "retry"
          "fallbackChains"
        ] "judge") "retry.fallbackChains.judge: the kind role judge has no list of its own";
        default-only-training-entry = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" "default" ]
          [ neon ]
        ) "retry.fallbackChains.default: its training entry is its only entry";
        fallback-on-any-with-training-entry =
          mutant workstation (setIn [ "settings" "retry" "fallbackOn" ] "any")
            "retry.fallbackOn: must be usage-limit while a fallback list holds an entry on a training provider";
        wait-for-usage-reset-with-training-entry =
          mutant workstation (setIn [ "settings" "retry" "waitForUsageReset" ] true)
            "retry.waitForUsageReset: must be declared false while a fallback list holds an entry on a training provider";
        neon-model-list-gains-entry =
          mutant workstation
            (setIn [ "settings" "retry" "fallbackChains" "google-ai-ultra/gemini-4-neon" ] [ "${opus}:medium" ])
            "retry.fallbackChains.google-ai-ultra/gemini-4-neon: the list of a training provider's model or role must be empty";
        second-agent-role-on-neon = mutant withNeonreview (setIn [
          "settings"
          "task"
          "agentModelOverrides"
          "reviewer"
        ] "@neonreview") "task.agentModelOverrides.reviewer: ${neon} reaches the training provider";
        second-role-via-neonreview-alias =
          mutant withNeonreview (setIn [ "settings" "modelRoles" "slow" ] "@neonreview")
            [
              "modelRoles.slow: ${neon} reaches the training provider"
              "retry.fallbackChains.slow: the list of a training provider's model or role must be empty"
            ];
        neonreview-list-gains-entry = mutant withNeonreview (setIn
          [ "settings" "retry" "fallbackChains" "neonreview" ]
          [ "${opus}:high" ]
        ) "retry.fallbackChains.neonreview: the list of a training provider's model or role must be empty";
        neonreview-use-withdrawn =
          mutant withNeonreview
            (setIn [ "terms" "google-ai-ultra" "acceptedUses" ] [ "retry.fallbackChains.default[last]" ])
            "modelRoles.neonreview: ${neon} reaches the training provider google-ai-ultra outside the declared exceptions";
        third-exception = mutant workstation (setIn [ "terms" "google-ai-ultra" "acceptedUses" ] (
          terms.google-ai-ultra.acceptedUses ++ [ "modelRoles.slow" ]
        )) "terms.google-ai-ultra.acceptedUses: modelRoles.slow is a third exception";
        table-role-unset = mutant workstation (dropIn [
          "settings"
          "modelRoles"
        ] "widget") "modelRoles.widget: a role of the table is unset";
        chat-role-without-list = mutant workstation (dropIn [
          "settings"
          "retry"
          "fallbackChains"
        ] "vision") "retry.fallbackChains.vision: the chat role vision has no list of its own";
        role-alias-to-nothing = mutant workstation (setIn [
          "settings"
          "task"
          "agentModelOverrides"
          "scout"
        ] "@sccout") "task.agentModelOverrides.scout: @sccout names no role";
        per-call-allow-names-training = mutant workstation (
          d:
          setIn [ "settings" "task" ] (
            d.settings.task
            // {
              perCallModel = "on";
              perCallModelAllow = [ "google-ai-ultra/gemini-4-neon" ];
            }
          ) d
        ) "task.perCallModelAllow: google-ai-ultra/gemini-4-neon reaches the training provider";
        per-call-empty-allow = mutant workstation (setIn [
          "settings"
          "task"
          "perCallModel"
        ] "eval") "task.perCallModel: eval with an empty task.perCallModelAllow";
        watchdog-advisor-on-training =
          mutant workstation
            (
              d:
              setIn
                [ "watchdog" "advisors" ]
                [
                  ((lib.head d.watchdog.advisors) // { model = "antigravity-cli/gemini-4-neon:xhigh"; })
                ]
                d
            )
            "watchdog.advisors[0](Watchdog).model: antigravity-cli/gemini-4-neon:xhigh reaches the training provider antigravity-cli";
        generate-image-enabled = mutant workstation (setIn [
          "settings"
          "generate_image"
          "enabled"
        ] true) "generate_image.enabled: must be declared false";
        provider-left-enabled = mutant workstation (setIn
          [ "settings" "disabledProviders" ]
          [ "openai-codex" ]
        ) "disabledProviders: antigravity-cli is missing";
        not-used-provider-named =
          mutant workstation (setIn [ "settings" "modelRoles" "commit" ] "openai-codex/gpt-5.6-luna:medium")
            "modelRoles.commit: openai-codex/gpt-5.6-luna:medium is on openai-codex, which is classed not-used";
        unclassified-model =
          mutant workstation
            (setIn [ "settings" "modelRoles" "tiny" ] "openrouter/google/gemini-3.5-flash-lite")
            "modelRoles.tiny: openrouter/google/gemini-3.5-flash-lite is on a provider or model the terms table does not class";
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.omp-model-routing = {
        class = "medium";
        measured = false;
      };
      checks.omp-model-routing = self.lib.mkJudgeCheck pkgs {
        name = "omp-model-routing";
        judge =
          case:
          let
            seen = routing.problems case.data;
            missing = lib.filter (e: !lib.any (lib.hasInfix e) seen) case.expect;
          in
          seen ++ map (e: "expected problem not raised: ${e}") missing;
        inherit cases;
      };
    };
}
