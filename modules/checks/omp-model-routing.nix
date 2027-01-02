# checks.x86_64-linux.omp-model-routing: flake.lib.ompModelRouting.problems
# finds no problem in literal declarations of a workstation home and a worker
# home, and exactly the problems each mutant targets. When an expected
# problem is not raised, the judge adds a line for it and one for every
# expectation, so the case exceeds its count whatever else it raised. The
# fixtures are literals and the terms table is the real one; they do not
# depend on the build system, so the check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      routing = self.lib.ompModelRouting;
      terms = self.lib.providerTerms;

      opus = "anthropic/claude-opus-5-6";
      fable = "anthropic/claude-fable-5-2";
      sonnet = "anthropic/claude-sonnet-5-6";
      haiku = "anthropic/claude-haiku-5-5";
      neon = "google-ai-ultra/gemini-4-neon:high";

      settings = {
        modelRoles = {
          default = "${opus}:medium";
          plan = "${opus}:medium";
          task = "${opus}:medium";
          vision = "${opus}:medium";
          slow = "${opus}:high";
          advisor = "${opus}:high";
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
            plan = [ neon ];
            task = [ neon ];
            vision = [ neon ];
            slow = [ neon ];
            advisor = [ neon ];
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
            "google-ai-ultra/gemini-helium" = [ ];
            judge = [ ];
          };
        };
        disabledProviders = [
          "antigravity-cli"
          "openai-codex"
        ];
        generate_image.enabled = false;
        live.endpoint = "http://127.0.0.1:0/v1";
        prewalk = {
          from = "@plan";
          into = "@default";
          autoTarget = "@initial";
        };
        mnemopi.llmMode = "smol";
        models.noSpotlight = true;
        spotlight.experiment.enabled = false;
        compaction = {
          methodOrder = [
            "remote"
            "shake"
          ];
          idleMethodOrder = [ "shake" ];
        };
      };

      watchdog.advisors = [
        {
          name = "Watchdog";
          model = "${opus}:xhigh";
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

      shared = {
        inherit
          settings
          watchdog
          models
          terms
          ;
        inherit (routing) requiredRoles;
      };
      perCallAllow = [
        opus
        sonnet
        haiku
        "google-ai-ultra/gemini-4-neon"
      ];
      neonReview = "google-ai-ultra/gemini-4-neon:xhigh";
      helium = "google-ai-ultra/gemini-helium:high";
      # The interactive home picks a task call's model from the allow list,
      # which omp grants only for a configured role's value, so Neon has the
      # review role. That role's list is the one keyed by its exact value.
      workstation = lib.recursiveUpdate shared {
        settings = {
          modelRoles.review = neonReview;
          task = {
            agentModelOverrides.reviewer = "@review";
            perCallModel = "on";
            perCallModelAllow = perCallAllow;
          };
          retry.fallbackChains = {
            review = [ ];
            ${neonReview} = [ "${opus}:max" ];
          };
        };
      };
      sonnet-neon = [
        "${sonnet}:medium"
        neon
      ];
      worker = lib.recursiveUpdate shared {
        allowTrainingFallbackOnAnyError = true;
        settings.retry.fallbackOn = "any";
        settings.retry.fallbackChains = {
          default = sonnet-neon;
          plan = sonnet-neon;
          task = sonnet-neon;
          vision = sonnet-neon;
          slow = [
            "${sonnet}:high"
            neon
          ];
          advisor = [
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
      # The interactive home with Spotlight on, Jev through Stencil, and the
      # omp pass last, after Neon and Helium.
      stencilOpus = "stencil/anthropic/claude-opus-5-6";
      spotlit = lib.recursiveUpdate workstation {
        allowSpotlight = true;
        settings = {
          modelRoles.judge = "stencil/jev-1.16.0";
          retry.fallbackChains = {
            default = [
              neon
              "${stencilOpus}:low"
            ];
            smol = [
              "${opus}:medium"
              helium
              "stencil/${sonnet}:high"
            ];
            commit = [
              "${haiku}:medium"
              helium
              "stencil/${sonnet}:high"
            ];
            ${neonReview} = [
              "${opus}:max"
              "${stencilOpus}:low"
            ];
            judge = [ "openrouter/typesafe/jev-1.14" ];
          };
          models.noSpotlight = false;
          spotlight.experiment.enabled = true;
          compaction = {
            methodOrder = [
              "remote"
              "spotlight"
              "shake"
            ];
            idleMethodOrder = [
              "spotlight"
              "shake"
            ];
          };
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
      trainingAt =
        site: selector:
        "${site}: ${selector} reaches the training provider google-ai-ultra outside the declared exceptions";
      onFable = site: selector: "${site}: ${selector} is Fable, which only a person picks";
      # Neon written literally at one settings path, which no exception covers.
      onNeon =
        path: site: mutant workstation (setIn ([ "settings" ] ++ path) neon) (trainingAt site neon);

      cases = lib.mapAttrs (_: c: c // { problems = lib.length c.expect; }) {
        control-workstation = control workstation;
        control-worker = control worker;
        control-agent-switches = control (
          lib.recursiveUpdate workstation {
            settings.task = {
              agentPrewalk.task = "on";
              agentPrewalkAuto.task = "False";
              agentAdvisor = {
                task = "true";
                reviewer = "OFF";
              };
            };
          }
        );
        control-preset-resolves-within = control (
          setIn [ "settings" "modelPresets" "cheap" "modelRoles" ] {
            default = "${sonnet}:medium";
            smol = "@default";
          } workstation
        );
        control-bare-target-on-own-provider = control (
          setIn
            [ "models" "providers" "openrouter" "models" ]
            [
              {
                id = "typesafe/jev-1.13";
                compactionModel = "typesafe/jev-1.14";
              }
            ]
            workstation
        );

        # The automatic planning step takes the plan role.
        plan-role-on-fable =
          mutant workstation (setIn [ "settings" "modelRoles" "plan" ] "${fable}:medium")
            [
              (onFable "modelRoles.plan" "${fable}:medium")
              (onFable "prewalk.from" "${fable}:medium")
            ];
        slow-role-on-fable = mutant workstation (setIn [ "settings" "modelRoles" "slow" ] "${fable}:high") (
          onFable "modelRoles.slow" "${fable}:high"
        );
        advisor-role-on-fable = mutant workstation (setIn [
          "settings"
          "modelRoles"
          "advisor"
        ] "${fable}:high") (onFable "modelRoles.advisor" "${fable}:high");
        later-fable-in-role = mutant workstation (setIn [
          "settings"
          "modelRoles"
          "slow"
        ] "anthropic/claude-fable-6:high") (onFable "modelRoles.slow" "anthropic/claude-fable-6:high");
        default-list-reaches-fable = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" "default" ]
          [
            fable
            neon
          ]
        ) (onFable "retry.fallbackChains.default[0]" fable);
        worker-plan-list-reaches-fable = mutant worker (setIn
          [ "settings" "retry" "fallbackChains" "plan" ]
          [
            fable
            neon
          ]
        ) (onFable "retry.fallbackChains.plan[0]" fable);
        agent-override-on-fable = mutant workstation (setIn [
          "settings"
          "task"
          "agentModelOverrides"
          "reviewer"
        ] fable) (onFable "task.agentModelOverrides.reviewer" fable);
        per-call-allow-on-fable = mutant workstation (setIn [
          "settings"
          "task"
          "perCallModelAllow"
        ] (perCallAllow ++ [ fable ])) (onFable "task.perCallModelAllow" fable);
        active-advisor-on-fable = mutant workstation (setIn
          [ "watchdog" "advisors" ]
          [
            {
              name = "Fable";
              model = "${fable}:xhigh";
            }
          ]
        ) (onFable "watchdog.advisors[0](Fable).model" "${fable}:xhigh");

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
        neon-after-omp-pass = mutant spotlit (setIn
          [ "settings" "retry" "fallbackChains" "default" ]
          [
            "${stencilOpus}:low"
            neon
          ]
        ) "retry.fallbackChains.default[1]: ${neon} reaches the training provider";
        claude-after-neon-and-pass = mutant spotlit (setIn
          [ "settings" "retry" "fallbackChains" "default" ]
          [
            neon
            "${stencilOpus}:low"
            "${sonnet}:medium"
          ]
        ) "retry.fallbackChains.default[0]: ${neon} reaches the training provider";
        helium-after-omp-pass = mutant spotlit (setIn
          [ "settings" "retry" "fallbackChains" "smol" ]
          [
            "${opus}:medium"
            "stencil/${sonnet}:high"
            helium
          ]
        ) "retry.fallbackChains.smol[2]: ${helium} reaches the training provider";
        helium-before-claude = mutant spotlit (setIn
          [ "settings" "retry" "fallbackChains" "commit" ]
          [
            helium
            "${haiku}:medium"
          ]
        ) "retry.fallbackChains.commit[0]: ${helium} reaches the training provider";
        helium-in-chat-list = mutant spotlit (setIn
          [ "settings" "retry" "fallbackChains" "default" ]
          [ helium ]
        ) "retry.fallbackChains.default[0]: ${helium} reaches the training provider";
        worker-small-list-reaches-helium = mutant worker (setIn
          [ "settings" "retry" "fallbackChains" "commit" ]
          [
            "${haiku}:medium"
            helium
          ]
        ) "retry.fallbackChains.commit[1]: ${helium} reaches the training provider";
        review-value-list-reaches-training = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" neonReview ]
          [ neon ]
        ) "retry.fallbackChains.${neonReview}[0]: ${neon} reaches the training provider";
        review-value-list-reaches-fable = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" neonReview ]
          [ "${fable}:max" ]
        ) (onFable "retry.fallbackChains.${neonReview}[0]" "${fable}:max");
        review-level-leaves-its-list =
          mutant workstation (setIn [ "settings" "modelRoles" "review" ] neon)
            "retry.fallbackChains.${neonReview}: the list of a training provider's model or role must be empty";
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
        preset-review-role-on-neon = mutant workstation (setIn [
          "settings"
          "modelPresets"
          "cheap"
          "modelRoles"
          "review"
        ] neon) (trainingAt "modelPresets.cheap.modelRoles.review" neon);
        agent-override-on-review = mutant workstation (setIn [
          "settings"
          "task"
          "agentModelOverrides"
          "security-reviewer"
        ] "@review") (trainingAt "task.agentModelOverrides.security-reviewer" neonReview);
        task-role-on-neon = mutant workstation (
          d:
          lib.recursiveUpdate d {
            settings.modelRoles.task = neon;
            settings.retry.fallbackChains.task = [ ];
          }
        ) (trainingAt "modelRoles.task" neon);
        review-list-gains-entry = mutant workstation (setIn
          [ "settings" "retry" "fallbackChains" "review" ]
          [ "${opus}:medium" ]
        ) "retry.fallbackChains.review: the list of a training provider's model or role must be empty";
        per-call-allow-on-unaccepted-training-provider =
          mutant workstation
            (setIn [ "settings" "task" "perCallModelAllow" ] (
              perCallAllow ++ [ "antigravity-cli/gemini-4-neon" ]
            ))
            "task.perCallModelAllow: antigravity-cli/gemini-4-neon reaches the training provider antigravity-cli outside the declared exceptions";
        per-call-allow-unclassified =
          mutant workstation
            (setIn [ "settings" "task" "perCallModelAllow" ] (
              perCallAllow ++ [ "openrouter/google/gemini-3.5-flash-lite" ]
            ))
            "task.perCallModelAllow: openrouter/google/gemini-3.5-flash-lite is on a provider or model the terms table does not class";
        per-call-empty-allow = mutant workstation (
          d:
          setIn [ "settings" "task" ] (
            d.settings.task
            // {
              perCallModel = "eval";
              perCallModelAllow = [ ];
            }
          ) d
        ) "task.perCallModel: eval with an empty task.perCallModelAllow";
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
        prewalk-from-on-neon = onNeon [ "prewalk" "from" ] "prewalk.from";
        prewalk-into-on-neon = onNeon [ "prewalk" "into" ] "prewalk.into";
        prewalk-auto-target-on-neon = onNeon [ "prewalk" "autoTarget" ] "prewalk.autoTarget";
        agent-prewalk-on-neon = onNeon [ "task" "agentPrewalk" "reviewer" ] "task.agentPrewalk.reviewer";
        agent-prewalk-auto-on-neon = onNeon [
          "task"
          "agentPrewalkAuto"
          "reviewer"
        ] "task.agentPrewalkAuto.reviewer";
        agent-advisor-on-neon = onNeon [ "task" "agentAdvisor" "reviewer" ] "task.agentAdvisor.reviewer";
        edit-magic-model-on-neon = onNeon [ "edit" "magic" "model" ] "edit.magic.model";
        sharpshooter-model-on-neon = onNeon [ "sharpshooter" "model" ] "sharpshooter.model";
        find-verify-model-on-neon = onNeon [ "find" "verifyModel" ] "find.verifyModel";
        preset-role-on-neon =
          mutant workstation
            (setIn [ "settings" "modelPresets" "cheap" "modelRoles" ] {
              default = neon;
              smol = "@default";
            })
            [
              (trainingAt "modelPresets.cheap.modelRoles.default" neon)
              (trainingAt "modelPresets.cheap.modelRoles.smol" neon)
            ];
        compaction-model-on-neon =
          mutant workstation
            (setIn
              [ "models" "providers" "openrouter" "models" ]
              [
                {
                  id = "typesafe/jev-1.13";
                  compactionModel = "google-ai-ultra/gemini-4-neon";
                }
              ]
            )
            (
              trainingAt "models.providers.openrouter.models[0](typesafe/jev-1.13).compactionModel" "google-ai-ultra/gemini-4-neon"
            );
        override-compaction-model-on-neon =
          mutant workstation
            (setIn [
              "models"
              "providers"
              "openrouter"
              "modelOverrides"
              "typesafe/jev-1.14"
              "compactionModel"
            ] "google-ai-ultra/gemini-4-neon")
            (
              trainingAt "models.providers.openrouter.modelOverrides.\"typesafe/jev-1.14\".compactionModel" "google-ai-ultra/gemini-4-neon"
            );
        promotion-target-bare-id-on-neon =
          mutant workstation
            (setIn
              [ "models" "providers" "google-ai-ultra" "models" ]
              [
                {
                  id = "gemini-4-neon-lite";
                  contextPromotionTarget = "gemini-4-neon";
                }
              ]
            )
            (
              trainingAt "models.providers.google-ai-ultra.models[0](gemini-4-neon-lite).contextPromotionTarget" "google-ai-ultra/gemini-4-neon"
            );
        override-promotion-target-on-neon =
          mutant workstation
            (setIn [
              "models"
              "providers"
              "openrouter"
              "modelOverrides"
              "typesafe/jev-1.14"
              "contextPromotionTarget"
            ] "google-ai-ultra/gemini-4-neon")
            (
              trainingAt "models.providers.openrouter.modelOverrides.\"typesafe/jev-1.14\".contextPromotionTarget" "google-ai-ultra/gemini-4-neon"
            );
        spotlight-experiment-enabled = mutant workstation (setIn [
          "settings"
          "spotlight"
          "experiment"
          "enabled"
        ] true) "spotlight.experiment.enabled: must be declared false";
        spotlight-experiment-undeclared = mutant workstation (dropIn [
          "settings"
          "spotlight"
          "experiment"
        ] "enabled") "spotlight.experiment.enabled: must be declared false";
        no-spotlight-false = mutant workstation (setIn [
          "settings"
          "models"
          "noSpotlight"
        ] false) "models.noSpotlight: must be declared true";
        no-spotlight-undeclared = mutant worker (dropIn [
          "settings"
          "models"
        ] "noSpotlight") "models.noSpotlight: must be declared true";
        method-order-names-spotlight = mutant workstation (setIn
          [ "settings" "compaction" "methodOrder" ]
          [
            "remote"
            "spotlight"
            "shake"
          ]
        ) "compaction.methodOrder: names spotlight";
        idle-method-order-undeclared = mutant worker (dropIn [ "settings" "compaction" ]
          "idleMethodOrder"
        ) "compaction.idleMethodOrder: unset, so omp's default, which names spotlight, applies";
        control-spotlight-allowed = control spotlit;
        spotlight-on-without-allowance = mutant spotlit (d: d // { allowSpotlight = false; }) [
          "models.noSpotlight: must be declared true"
          "spotlight.experiment.enabled: must be declared false"
          "compaction.methodOrder: names spotlight"
          "compaction.idleMethodOrder: names spotlight"
        ];
        spotlight-allowed-other-endpoint = mutant spotlit (setIn
          [
            "settings"
            "spotlight"
            "url"
          ]
          "https://spotlight.example.com/v1"
        ) "spotlight.url: https://spotlight.example.com/v1 is an endpoint no entry";
        stencil-model-unclassified =
          mutant spotlit (setIn [ "settings" "modelRoles" "task" ] "stencil/google/gemini-4-neon:high")
            "modelRoles.task: stencil/google/gemini-4-neon:high is on a provider or model the terms table does not class";
        stencil-provider-declared = mutant workstation (setIn [ "models" "providers" "stencil" "baseUrl" ]
          "https://cloud.stencil.so/v1"
        ) "models.providers.stencil: a session on provider stencil may call Stencil Spotlight";
        spotlight-url-declared = mutant workstation (setIn [ "settings" "spotlight" "url" ]
          "https://spotlight.example.com/v1"
        ) "spotlight.url: https://spotlight.example.com/v1 is an endpoint no entry";
        mnemopi-llm-remote =
          mutant workstation
            (
              d:
              lib.recursiveUpdate d {
                settings.mnemopi = {
                  llmMode = "remote";
                  llmBaseUrl = "https://llm.example.com/v1";
                };
              }
            )
            "mnemopi.llmMode: remote sends memory extraction to mnemopi.llmBaseUrl (https://llm.example.com/v1), an endpoint no entry";
        mnemopi-embedding-api-url = mutant workstation (setIn [ "settings" "mnemopi" "embeddingApiUrl" ]
          "https://embed.example.com/v1"
        ) "mnemopi.embeddingApiUrl: https://embed.example.com/v1 is an endpoint no entry";
        provider-remote-compaction-endpoint =
          mutant workstation
            (setIn [
              "models"
              "providers"
              "openrouter"
              "remoteCompaction"
              "endpoint"
            ] "https://compact.example.com/v1")
            "models.providers.openrouter.remoteCompaction.endpoint: https://compact.example.com/v1 is an endpoint no entry";
        model-remote-compaction-v2-endpoint =
          mutant workstation
            (setIn
              [ "models" "providers" "openrouter" "models" ]
              [
                {
                  id = "typesafe/jev-1.13";
                  remoteCompaction.v2Endpoint = "https://compact.example.com/v2";
                }
              ]
            )
            "models.providers.openrouter.models[0](typesafe/jev-1.13).remoteCompaction.v2Endpoint: https://compact.example.com/v2 is an endpoint no entry";
        override-remote-compaction-streaming-endpoint =
          mutant workstation
            (setIn [
              "models"
              "providers"
              "openrouter"
              "modelOverrides"
              "typesafe/jev-1.14"
              "remoteCompaction"
              "streamingEndpoint"
            ] "https://stream.example.com/v1")
            "models.providers.openrouter.modelOverrides.\"typesafe/jev-1.14\".remoteCompaction.streamingEndpoint: https://stream.example.com/v1 is an endpoint no entry";
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.omp-model-routing.class = "small";
      checks.omp-model-routing = self.lib.mkJudgeCheck pkgs {
        name = "omp-model-routing";
        judge =
          case:
          let
            seen = routing.problems case.data;
            missing = lib.filter (e: !lib.any (lib.hasInfix e) seen) case.expect;
          in
          if missing == [ ] then
            seen
          else
            seen
            ++ map (e: "expected problem not raised: ${e}") missing
            ++ map (e: "expected: ${e}") case.expect;
        inherit cases;
      };
    };
}
