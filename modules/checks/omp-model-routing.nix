# checks.x86_64-linux.omp-model-routing: flake.lib.ompModelRouting.problems
# finds no problem in literal declarations of a workstation home and a worker
# home, and exactly the problems each mutant targets. An expected problem the
# judge does not raise is added to its messages, so a mutant that raises
# another problem fails its count. The fixtures are literals and the terms
# table is the real one; they do not depend on the build system, so the check
# runs on x86_64-linux only.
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
          plan = "${fable}:medium";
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
            default = [ neon ];
            plan = [
              "${opus}:medium"
              neon
            ];
            task = [ neon ];
            vision = [ neon ];
            slow = [
              "${opus}:high"
              neon
            ];
            advisor = [
              "${opus}:high"
              neon
            ];
            smol = [ "${opus}:medium" ];
            commit = [ "${haiku}:medium" ];
            tiny = [ "${sonnet}:medium" ];
            memory = [ "${sonnet}:medium" ];
            widget = [ "${haiku}:medium" ];
            scout = [ neon ];
            ${fable} = [
              opus
              "google-ai-ultra/gemini-4-neon"
            ];
            "google-ai-ultra/gemini-4-neon" = [ ];
            judge = [ ];
          };
        };
        disabledProviders = [
          "antigravity-cli"
          "openai-codex"
        ];
        generate_image.enabled = false;
        live.endpoint = "http://127.0.0.1:0/v1";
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
      sonnet-neon = [
        "${sonnet}:medium"
        neon
      ];
      worker = lib.recursiveUpdate workstation {
        allowTrainingFallbackOnAnyError = true;
        settings.retry.fallbackOn = "any";
        settings.retry.fallbackChains = {
          default = sonnet-neon;
          plan = [
            "${opus}:medium"
            "${sonnet}:medium"
            neon
          ];
          task = sonnet-neon;
          vision = sonnet-neon;
          slow = [
            "${opus}:high"
            "${sonnet}:high"
            neon
          ];
          advisor = [
            "${opus}:high"
            "${sonnet}:high"
            neon
          ];
          scout = sonnet-neon;
          ${fable} = [
            opus
            sonnet
            "google-ai-ultra/gemini-4-neon"
          ];
        };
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

        smol-list-reaches-neon =
          mutant workstation (setIn [ "settings" "retry" "fallbackChains" "smol" ] [ neon ])
            "retry.fallbackChains.smol[0]: ${neon} reaches the training provider google-ai-ultra outside the declared exceptions";
        commit-list-reaches-neon =
          mutant workstation
            (setIn
              [ "settings" "retry" "fallbackChains" "commit" ]
              [
                "${haiku}:medium"
                neon
              ]
            )
            "retry.fallbackChains.commit[1]: ${neon} reaches the training provider google-ai-ultra outside the declared exceptions";
        neon-not-last-in-plan = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" "plan" ]
          [
            neon
            "${opus}:medium"
          ]
        ) "retry.fallbackChains.plan[0]: ${neon} reaches the training provider";
        neon-not-last-in-fable-list = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" fable ]
          [
            "google-ai-ultra/gemini-4-neon"
            opus
          ]
        ) "retry.fallbackChains.${fable}[0]: google-ai-ultra/gemini-4-neon reaches the training provider";
        default-last-on-unaccepted-training-provider =
          mutant workstation
            (setIn [ "settings" "retry" "fallbackChains" "default" ] [ "antigravity-cli/gemini-4-neon:high" ])
            [
              "retry.fallbackChains.default[0]: antigravity-cli/gemini-4-neon:high reaches the training provider antigravity-cli"
              "retry.fallbackChains.\"antigravity-cli/gemini-4-neon\": must be declared empty"
            ];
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
        fallback-on-any-with-training-entry =
          mutant workstation (setIn [ "settings" "retry" "fallbackOn" ] "any")
            "retry.fallbackOn: must be usage-limit while a fallback list holds an entry on a training provider";
        worker-without-any-error-permit =
          mutant worker (d: d // { allowTrainingFallbackOnAnyError = false; })
            "retry.fallbackOn: must be usage-limit while a fallback list holds an entry on a training provider";
        worker-neon-not-last-in-default = mutant worker (setIn
          [ "settings" "retry" "fallbackChains" "default" ]
          [
            neon
            "${sonnet}:medium"
          ]
        ) "retry.fallbackChains.default[0]: ${neon} reaches the training provider";
        worker-smol-list-reaches-neon =
          mutant worker (setIn [ "settings" "retry" "fallbackChains" "smol" ] sonnet-neon)
            "retry.fallbackChains.smol[1]: ${neon} reaches the training provider google-ai-ultra outside the declared exceptions";
        wait-for-usage-reset-with-training-entry =
          mutant workstation (setIn [ "settings" "retry" "waitForUsageReset" ] true)
            "retry.waitForUsageReset: must be declared false while a fallback list holds an entry on a training provider";
        neon-model-list-gains-entry =
          mutant workstation
            (setIn [ "settings" "retry" "fallbackChains" "google-ai-ultra/gemini-4-neon" ] [ "${opus}:medium" ])
            "retry.fallbackChains.google-ai-ultra/gemini-4-neon: the list of a training provider's model or role must be empty";
        neon-model-list-missing =
          mutant workstation (dropIn [ "settings" "retry" "fallbackChains" ] "google-ai-ultra/gemini-4-neon")
            "retry.fallbackChains.\"google-ai-ultra/gemini-4-neon\": must be declared empty while a fallback list holds an entry on google-ai-ultra/gemini-4-neon";
        agent-override-on-neon = mutant workstation (setIn [
          "settings"
          "task"
          "agentModelOverrides"
          "reviewer"
        ] neon) "task.agentModelOverrides.reviewer: ${neon} reaches the training provider";
        neonreview-role-on-neon =
          mutant workstation
            (
              d:
              lib.recursiveUpdate d {
                settings.modelRoles.neonreview = neon;
                settings.retry.fallbackChains.neonreview = [ ];
              }
            )
            "modelRoles.neonreview: ${neon} reaches the training provider google-ai-ultra outside the declared exceptions";
        undeclared-exception = mutant workstation (setIn [ "terms" "google-ai-ultra" "acceptedUses" ] (
          terms.google-ai-ultra.acceptedUses ++ [ "modelRoles.slow" ]
        )) "terms.google-ai-ultra.acceptedUses: modelRoles.slow is an exception beyond the declared";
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
        control-live-voice = control (
          setIn [ "settings" "live" "endpoint" ] "http://127.0.0.1:9932/v1" workstation
        );
        control-live-voice-ipv6 = control (
          setIn [ "settings" "live" "endpoint" ] "http://[::1]:9932/v1" workstation
        );
        live-endpoint-unset = mutant workstation (dropIn [
          "settings"
          "live"
        ] "endpoint") "live.endpoint: unset, so /live signals Codex";
        live-endpoint-openai = mutant workstation (setIn [ "settings" "live" "endpoint" ]
          "https://api.openai.com/v1"
        ) "live.endpoint: https://api.openai.com/v1 is on api.openai.com, which no local entry";
        live-endpoint-mesh = mutant workstation (setIn [
          "settings"
          "live"
          "endpoint"
        ] "http://[fddb:4344:343b:14b9::1]:9932/v1") "is on [fddb:4344:343b:14b9::1], which no local entry";
        live-endpoint-look-alike = mutant workstation (setIn [
          "settings"
          "live"
          "endpoint"
        ] "http://127.0.0.1.example.com:9932/v1") "is on 127.0.0.1.example.com, which no local entry";
        live-endpoint-https-loopback = mutant workstation (setIn [
          "settings"
          "live"
          "endpoint"
        ] "https://127.0.0.1:9932/v1") "live.endpoint: https://127.0.0.1:9932/v1 is not http";
        live-api-key = mutant workstation (setIn [
          "settings"
          "live"
          "apiKey"
        ] "OPENAI_API_KEY") "live.apiKey: declared";
        role-on-loopback = mutant workstation (setIn [
          "settings"
          "modelRoles"
          "tiny"
        ] "loopback/x") "modelRoles.tiny: loopback/x is on loopback, which is classed local";
        worker-live-endpoint-openai = mutant worker (setIn [
          "settings"
          "live"
          "endpoint"
        ] "https://api.openai.com/v1") "live.endpoint: https://api.openai.com/v1 is on api.openai.com";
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
