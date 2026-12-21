# omp (oh-my-pi), a coding agent, as a member of the homeManager.ai aggregate.
#
# oh-my-pi is a fork of pi and does ship a home-manager module, exported from
# its own flake as homeManagerModules.omp. This file deliberately does not
# import it: its `settings` writes ~/.omp/agent/config.yml as a read-only store
# symlink, while omp's settings singleton persists to that same file
# (packages/coding-agent/src/config/settings.ts). The files below are rendered
# by managedConfigs instead, which rewrites them from the declaration on every
# activation and keeps only the keys listed as appOwned.
#
# If upstream's module later grows options worth having, adopting it is
# deleting these declarations and adding one imports line.
#
# Three files omp writes at runtime are nix-owned, all at user scope:
# config.yml from the /settings, /model, and /theme screens, WATCHDOG.yml
# whole from the /advisor editor (src/modes/components/advisor-config.ts), and
# models.yml, whose providerIcons the provider-icon picker writes
# (src/config/provider-icons.ts). A runtime change to a key not listed in
# appOwned lasts until the next activation.
# WATCHDOG.yml is discovered at ${configDir}/WATCHDOG.yml and combined with any
# project-level roster rather than overridden by it (src/advisor/watchdog.ts
# collectConfigCandidates), so what is declared here is the fleet-wide baseline.
#
# No other runtime-written file is declared. Since omp 18.1.5 user-level
# configuration under other tools' directories (~/.claude, ~/.codex,
# ~/.gemini, ...) loads only when opted in through enabledProviders
# (src/capability/index.ts isUserSourceEnabled); only ~/.omp/agent and
# ~/.agents load by default. Skills
# therefore reach omp through ~/.agents/skills, and its user-level context file
# is ~/.omp/agent/AGENTS.md, written by programs.agents-md. It does not inherit
# ~/.pi/agent as a configuration root the way atomic does; only the LSP loader
# consults ~/.pi/agent/lsp.* (src/lsp/config.ts), so
# aiAgentSettings.piOnlyExtensions has no bearing on it.
#
# Of the LSP servers only TOML's and Markdown's are declared, in lsp.yml,
# which omp only reads: its registry (src/lsp/defaults.json) has no TOML
# server, and its Markdown one, marksman, has no aarch64-darwin build in the
# cache. The rest it detects by root marker and PATH
# (modules/home/development/language-servers.nix). loadConfig
# (src/lsp/config.ts) warms up every server whose marker is in the session
# directory. tombi starts at our repository roots (`.git`, `.jj` for a
# secondary jj workspace) and Rust, Python and Nix project files;
# markdown-oxide only where a .moxide.toml asks for it, since indexing this
# repository's Markdown took 5.6 s and 751 MiB.
#
# Outside the configuration directory, programs.omp.browserRelay.extension
# copies omp's browser relay Chrome extension to a fixed real directory for
# Helium to load unpacked, and programs.omp.browserRelay.nativeHost links the
# native messaging host manifest that extension connects to into Helium's
# NativeMessagingHosts directory; README.md beside this file covers the manual
# step.
{ config, ... }:
let
  managedConfigsModule = config.flake.modules.homeManager.managedConfigs;
  routing = config.flake.lib.ompModelRouting;
  inherit (config.flake.lib) providerTerms;
  content =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      cfg = config.programs.omp;
      routingProblems = routing.problems {
        inherit (cfg) settings watchdog models;
        terms = providerTerms;
        inherit (routing) requiredRoles;
        # Declared only by the Omnigent worker module.
        allowTrainingFallbackOnAnyError = lib.attrByPath [
          "routing"
          "allowTrainingFallbackOnAnyError"
        ] false cfg;
      };
      relayExtension = cfg.browserRelay.extension;
      relayNativeHost = cfg.browserRelay.nativeHost;
      # omp's fastembed runtime, built on x86_64-linux (null elsewhere). omp
      # installs into ~/.omp/cache/fastembed-runtime/<versionKey> from the npm
      # registry unless every package it probes is already there
      # (packages/utils/src/runtime-install.ts ensureRuntimeInstalled), so the
      # home links the package at its homeTarget. omp looks elsewhere in two
      # cases (packages/utils/src/dirs.ts DirResolver): once $XDG_CACHE_HOME/omp
      # exists it uses that cache root (xdg.enable, core/xdg.nix, sets
      # XDG_CACHE_HOME), and a named profile moves the root under
      # profiles/<name>; there omp installs its own copy from the registry.
      fastembedRuntime = pkgs.omp-fastembed-runtime or null;
      linkFastembedRuntime = cfg.enable && fastembedRuntime != null;
      # Chromium's crx_file::id_util::GenerateIdForPath, as omp computes it
      # (src/tools/browser/relay/extension-files.ts extensionIdForPath).
      chromiumExtensionIdForPath =
        path:
        builtins.replaceStrings (lib.stringToCharacters "0123456789abcdef")
          (lib.stringToCharacters "abcdefghijklmnop")
          (builtins.substring 0 32 (builtins.hashString "sha256" path));
      yamlFormat = pkgs.formats.yaml { };
      # A store script rather than omp's own ~/.omp/browser-relay/native-host:
      # while that file exists, omp's start-up sync rewrites it to exec the
      # unwrapped binary and rewrites the manifests of the browsers omp knows
      # (src/tools/browser/relay/native-host-manifest.ts refreshRelayNativeHost).
      # The browser passes the caller's origin as arguments, which omp's own
      # launcher drops as well.
      nativeHostLauncher = pkgs.writeShellScript "omp-browser-relay-native-host" ''
        exec ${lib.getExe cfg.package} browser-relay native-host
      '';
      nativeHostManifest = pkgs.writeText "sh.omp.browser.json" (
        builtins.toJSON {
          name = "sh.omp.browser";
          description = "omp browser native messaging host";
          path = "${nativeHostLauncher}";
          type = "stdio";
          allowed_origins = [ "chrome-extension://${relayNativeHost.extensionId}/" ];
        }
      );
      # omp merges a project's .omp config over config.yml; only an overlay
      # named by PI_CONFIG_FILES, the command line and the environment rank
      # above it (src/config/settings.ts getProvenance), so the Spotlight keys
      # are repeated in an overlay.
      spotlightOverlay = "${cfg.configDir}/spotlight-off.yml";
    in
    {
      imports = [ managedConfigsModule ];

      options.programs.omp = {
        enable = lib.mkEnableOption "omp, a coding agent forked from pi with an IDE, LSP, and DAP surface wired in";

        package = lib.mkOption {
          type = lib.types.package;
          default = pkgs.llm-agents.omp;
          defaultText = lib.literalExpression "pkgs.llm-agents.omp";
          description = ''
            The omp package to install. Sourced from the llm-agents input rather
            than oh-my-pi's own flake, whose module defaults its package option to
            that flake's build: llm-agents is covered by the numtide cache this
            fleet already substitutes from (lib/caches.nix), so a version bump
            arrives as a substitution instead of a source build.
          '';
        };

        configDir = lib.mkOption {
          type = lib.types.str;
          default = "${config.home.homeDirectory}/.omp/agent";
          description = "Directory omp reads its configuration and runtime state from.";
        };

        settings = lib.mkOption {
          type = yamlFormat.type;
          default = { };
          description = ''
            Content of {file}`config.yml`, rewritten on every activation.
            setupVersion and dev.autoqaConsent are kept from the existing file;
            every other key omp writes lasts until the next activation.
          '';
        };

        watchdog = lib.mkOption {
          type = yamlFormat.type;
          default = { };
          description = ''
            Content of {file}`WATCHDOG.yml`, the advisor roster the
            {command}`/advisor` editor reads and rewrites, replaced wholesale
            on every activation.
          '';
        };

        models = lib.mkOption {
          type = yamlFormat.type;
          default = { };
          description = ''
            Content of {file}`models.yml`, the provider and model overrides,
            rewritten on every activation. providerIcons is kept from the
            existing file.
          '';
        };

        browserRelay.extension = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = pkgs.stdenv.hostPlatform.isDarwin;
            defaultText = lib.literalExpression "pkgs.stdenv.hostPlatform.isDarwin";
            description = ''
              Whether to copy omp's browser relay extension into
              {option}`programs.omp.browserRelay.extension.directory` on every
              activation, for a Chromium browser to load unpacked.
            '';
          };

          package = lib.mkOption {
            type = lib.types.package;
            default = pkgs.omp-browser-relay-extension.override { ompPackage = cfg.package; };
            defaultText = lib.literalExpression "pkgs.omp-browser-relay-extension.override { ompPackage = config.programs.omp.package; }";
            description = ''
              The extension files, written by the same omp that
              {option}`programs.omp.package` installs, so the extension's
              version stamp matches the relay it talks to.
            '';
          };

          directory = lib.mkOption {
            type = lib.types.str;
            default = "${config.home.homeDirectory}/.omp/browser-relay/extension";
            description = ''
              Real directory the extension is mirrored into. The default is the
              directory omp's own relay updates, so both write the same files.
            '';
          };
        };

        browserRelay.nativeHost = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = relayExtension.enable;
            defaultText = lib.literalExpression "config.programs.omp.browserRelay.extension.enable";
            description = ''
              Whether to register omp's native messaging host, `sh.omp.browser`,
              in each of {option}`programs.omp.browserRelay.nativeHost.browserDirectories`.
              The extension starts the relay by connecting to this host, which
              runs {command}`omp browser-relay native-host` from the wrapped
              {option}`programs.omp.package`; without the registration the
              browser refuses the connection and no relay comes up.
            '';
          };

          extensionId = lib.mkOption {
            type = lib.types.strMatching "[a-p]{32}";
            default = chromiumExtensionIdForPath relayExtension.directory;
            defaultText = lib.literalMD "derived from {option}`programs.omp.browserRelay.extension.directory`";
            description = ''
              ID of the extension the host admits, written into the manifest's
              `allowed_origins`. Chromium derives the ID of an unpacked
              extension from the resolved path of its directory (the first 128
              bits of the path's SHA-256, written as the letters a to p), so the
              default is computed from
              {option}`programs.omp.browserRelay.extension.directory`, which
              must therefore contain no symlinks.
            '';
          };

          browserDirectories = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ "Library/Application Support/net.imput.helium" ];
            description = ''
              Browser user data directories, relative to the home directory,
              that receive {file}`NativeMessagingHosts/sh.omp.browser.json`.
              {command}`omp browser-relay install` registers the host itself in
              the Chromium browsers omp knows; Helium is not among them in omp
              19.2.1.
            '';
          };
        };

        ovnfs = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
            description = ''
              Whether to point omp's `ovnfs.path` setting at
              {option}`programs.omp.ovnfs.package`, without putting ovnfs on PATH.

              That setting alone turns omp's ovnfs integration on: from 18.17.0
              omp treats ovnfs as present whenever `ovnfs.path`, else `ovnfs` on
              PATH, resolves to an executable (src/task/settings.ts
              ovnfsCommand). The system prompt then carries a "Separate
              checkouts" rule that agents MUST use `ovnfs new` rather than
              `git worktree add`, `git clone` or `cp -r` unless the user asks for
              those (src/prompts/system/system-prompt.md), `grep` and `glob`
              inside an ovnfs checkout search through its daemon, and the bash
              git guard names ovnfs in its hints. Isolated subagents use ovnfs
              checkouts only where `task.isolation.enabled` (off by default) is
              set and `isolation.backend` is `auto`; this option sets neither.

              The operator decided on 2026-11-14 that ovnfs is not to be enabled on any machine in the near term.
              It is packaged (pkgs/by-name/ovnfs) to follow its development.
              Enabling it makes every omp session's system prompt require `ovnfs new` for separate checkouts, which contradicts the fleet context's jj development join and worktree rules.
              ovnfs 0.5 and later create non-colocated jj workspaces, which this flake repository does not support: modules/home/ai/plugins/agent-context-vcs-jj/.apm/instructions/040-worktree-interop-and-external-frameworks.instructions.md states that a non-colocated jj workspace is never valid in a flake repository.
            '';
          };

          package = lib.mkPackageOption pkgs "ovnfs" { };
        };
      };

      config = {
        programs.omp = {
          enable = lib.mkDefault true;

          settings = {
            # omp kept pi's key name and semantics for this one
            # (src/config/settings-schema.ts), so the fleet-wide default reaches a
            # third pi-lineage agent from the same expression.
            hideThinkingBlock = lib.mkDefault config.aiAgentSettings.hideThinkingBlock;
            symbolPreset = lib.mkDefault "nerd";
            startup = {
              quiet = lib.mkDefault true;
              checkUpdate = lib.mkDefault false;
            };
            # Named for omp's own theme registry rather than the catppuccin flavor
            # aiAgentSettings.theme carries, which pi and atomic resolve against a
            # vendored theme file; the two are not interchangeable strings.
            theme.dark = lib.mkDefault "dark-catppuccin";

            # 180000 rather than upstream's 30000: a clone's first export has to
            # realise the flake devshell, 7.4s here against a populated nix store
            # and minutes when the closure must be built, and overrunning the
            # budget runs the command without the devshell rather than failing.
            # direnv is pinned at its own default so a change to that default
            # shows up as a diff here.
            bash = {
              direnv = lib.mkDefault "auto";

              direnvLoadTimeoutMs = lib.mkDefault 180000;
            };
            todo.reminders = lib.mkDefault false;
            # Roles are assigned by what consumes them (src/config/model-roles.ts
            # names the nine built-ins; the greps below locate each consumer),
            # which is how this stays comparable to the atomic and claude-code
            # splits without pretending the three agents share a role vocabulary.
            #
            # Opus 5.6 runs the session, planning and delegated work, and
            # Fable 5.2 reviews and advises. Every chat role names its model
            # and a fallback list of its own, so none inherits `default`'s.
            # The Anthropic roles run at medium for the same reason they do
            # in atomic and claude-code.
            modelRoles = {
              # The session model.
              default = lib.mkDefault "anthropic/claude-opus-5-6:medium";
              # Plan mode (src/modes/interactive-mode.ts resolveRoleModelWithThinking),
              # on Fable with slow and advisor: low-volume roles, since Fable
              # has a small weekly cap of its own.
              plan = lib.mkDefault "anthropic/claude-fable-5-2:medium";
              # The bundled `task` subagent carries model "@task"
              # (src/task/agents.ts), so this is the delegated-worker model.
              task = lib.mkDefault "anthropic/claude-opus-5-6:medium";
              # The `reviewer` agent carries model "@slow"
              # (src/prompts/agents/reviewer.md), and advisor reuses the slow
              # chain without inheriting the primary.
              slow = lib.mkDefault "anthropic/claude-fable-5-2:high";
              advisor = lib.mkDefault "anthropic/claude-fable-5-2:high";
              # smol drives `sonic`; `scout` has a role of its own below.
              smol = lib.mkDefault "anthropic/claude-sonnet-5-6:medium";
              vision = lib.mkDefault "anthropic/claude-opus-5-6:medium";
              commit = lib.mkDefault "anthropic/claude-sonnet-5-6:medium";
              # Titles and the unexpected-stop classifier.
              tiny = lib.mkDefault "anthropic/claude-haiku-5-5:medium";
              # mnemopi fact extraction (src/mnemopi/backend.ts
              # resolveMnemopiProviderOptions resolves the memory role chain).
              memory = lib.mkDefault "anthropic/claude-haiku-5-5:medium";
              widget = lib.mkDefault "anthropic/claude-sonnet-5-6:medium";
              # A custom role, so scout's fallback list is its own and never
              # default's.
              scout = lib.mkDefault "anthropic/claude-opus-5-6:medium";
              # find, auto-graph and eval judge() only, on the zero-retention
              # endpoint that models.yml below pins; the empty list keeps
              # omp's catalog judge list, which names providers outside the
              # terms table, from being tried after it.
              judge = lib.mkDefault "openrouter/typesafe/jev-1.14";
            };

            # The per-agent analog of atomic's subagents.agentOverrides.
            # `scout`, omp's read-only research agent, runs through the scout
            # role above, at the Opus tier of atomic's codebase-* agents
            # rather than sonic's mechanical tier.
            task.agentModelOverrides = {
              scout = lib.mkDefault "@scout";
            };
            # Each chat role has its own list. Neon through google-ai-ultra,
            # a training provider the terms table (modules/lib/provider-terms.nix)
            # accepts only as the last entry of the lists named there, is the
            # cross-provider backstop; the list keyed by the Neon model is
            # empty, so a session on Neon goes no further. High-volume roles
            # never fall back to Fable.
            retry.fallbackChains = {
              default = lib.mkDefault [ "google-ai-ultra/gemini-4-neon:high" ];
              plan = lib.mkDefault [
                "anthropic/claude-opus-5-6:medium"
                "google-ai-ultra/gemini-4-neon:high"
              ];
              task = lib.mkDefault [ "google-ai-ultra/gemini-4-neon:high" ];
              vision = lib.mkDefault [ "google-ai-ultra/gemini-4-neon:high" ];
              slow = lib.mkDefault [
                "anthropic/claude-opus-5-6:high"
                "google-ai-ultra/gemini-4-neon:high"
              ];
              advisor = lib.mkDefault [
                "anthropic/claude-opus-5-6:high"
                "google-ai-ultra/gemini-4-neon:high"
              ];
              smol = lib.mkDefault [ "anthropic/claude-opus-5-6:medium" ];
              commit = lib.mkDefault [ "anthropic/claude-haiku-5-5:medium" ];
              tiny = lib.mkDefault [ "anthropic/claude-sonnet-5-6:medium" ];
              memory = lib.mkDefault [ "anthropic/claude-sonnet-5-6:medium" ];
              widget = lib.mkDefault [ "anthropic/claude-haiku-5-5:medium" ];
              scout = lib.mkDefault [ "google-ai-ultra/gemini-4-neon:high" ];
              # A list keyed by model is matched before any role
              # (src/session/retry-fallback-chains.ts), so this list, not
              # plan's, slow's or advisor's, applies to every session on Fable.
              # A key without a thinking level matches the model at any level,
              # and an entry without one keeps the session's level.
              "anthropic/claude-fable-5-2" = lib.mkDefault [
                "anthropic/claude-opus-5-6"
                "google-ai-ultra/gemini-4-neon"
              ];
              "google-ai-ultra/gemini-4-neon" = lib.mkDefault [ ];
              judge = lib.mkDefault [ ];
            };
            # Only an error omp classes as a usage limit walks a list; rate
            # limits, 5xx, network and auth errors retry on the same model.
            # Omnigent worker homes set "any".
            retry.fallbackOn = lib.mkDefault "usage-limit";
            # A same-provider candidate (Fable after Opus) is not skipped on a
            # rate limit for a turn whose thinking Opus signed.
            retry.rateLimitWalksChain = lib.mkDefault true;
            # omp's default, declared so a change shows as a diff: on, a usage
            # limit waits for its reset and never walks the list.
            retry.waitForUsageReset = lib.mkDefault false;
            # Providers no declared role may reach, so a selector naming one
            # is refused rather than resolved.
            disabledProviders = lib.mkDefault [
              "antigravity-cli"
              "openai-codex"
            ];
            generate_image.enabled = lib.mkDefault false;
            # Unset, /live signals OpenAI's Codex with any stored sign-in and
            # omp has no setting that turns /live off. Nothing can listen on
            # port 0, so a home without the live-voice module fails the call.
            live.endpoint = lib.mkDefault "http://127.0.0.1:0/v1";

            # Fable requests blocked by Anthropic's safety classifier retry
            # server-side on the models omp's catalog names for Fable
            # (`server-side-fallback-models` in packages/catalog's
            # anthropic.kdl, applied by src/session/settings-stream-fn.ts).
            # Off upstream; kept for sessions where Fable is picked by hand.
            providers.anthropic.serverSideFallback = lib.mkDefault true;

            # Every model compacts at 54% of its context window, so a 1M-token
            # window compacts near 540K (src/agent compaction.ts
            # resolveThresholdTokens; values outside 1..99 are clamped). A
            # compaction.modelThresholds entry for a model replaces this
            # percentage. The background summary has no setting of its own
            # and starts 32K tokens below the trigger
            # (src/session/speculation-lead.ts).
            compaction.thresholdPercent = lib.mkDefault 54;

            # Idle shake runs only before the first prompt to a session left
            # idle past compaction.idleTimeoutSeconds or with an expired cache,
            # trimming it toward compaction.spotlightTargetTokens (a budget
            # only; shake calls no service) and spilling what it cuts to
            # local:// files. Omnigent worker homes turn it off.
            compaction.idleEnabled = lib.mkDefault true;
            compaction.idleMethodOrder = lib.mkDefault [ "shake" ];
            compaction.idleThresholdTokens = lib.mkDefault 500000;

            # No session content goes to Stencil Spotlight under any Stencil
            # credential, a Tern pane's sign-in included. models.noSpotlight
            # gates every Spotlight client (src/spotlight/access.ts
            # spotlightAllowed) except in a session on provider stencil, so
            # neither method order names spotlight, as omp's defaults do
            # (src/session/compaction/registry.ts); this one is the default
            # without it. spotlight.experiment.enabled gates find ranking and
            # tool-output shaping (src/spotlight/session.ts).
            models.noSpotlight = true;
            spotlight.experiment.enabled = false;
            compaction.methodOrder = [
              "remote"
              "snapcompact"
              "handoff"
              "shake"
              "smolscan"
              "soft"
            ];
            # The agent context and skills describe the hashline edit tool;
            # omp's default edit.mode is sloppy from 19.5.0
            # (src/edit/settings.ts).
            edit.mode = lib.mkDefault "hashline";
            ovnfs = lib.mkIf cfg.ovnfs.enable {
              path = lib.getExe cfg.ovnfs.package;
            };
            # Mnemopi is omp's local memory backend: a SQLite store the agent
            # opens in-process (src/mnemopi/state.ts hands the Mnemopi library a
            # dbPath and a bank), with no service, no token and no network hop
            # on either the retain or the recall path. Only backend and scoping
            # change behaviour; the rest restate the schema defaults omp carries
            # at 18.0.3 (the mnemopi.* block of src/config/settings-schema.ts),
            # declared so an upstream default change surfaces as a diff here
            # rather than as a silent shift in what the fleet retains.
            #
            # dbPath and bank are omitted rather than restated, because both
            # default to undefined and what matters is what they resolve to:
            # dbPath becomes ~/.omp/agent/memories/mnemopi/mnemopi.db
            # (src/mnemopi/config.ts), and under the scoping chosen below bank
            # resolves to the single shared bank `default`.
            memory.backend = lib.mkDefault "mnemopi";
            mnemopi = {
              # The one deviation from upstream, which defaults to per-project.
              #
              # Two facts rule per-project out. Its bank name embeds
              # Bun.hash(path.resolve(cwd)) (src/mnemopi/config.ts
              # projectBankSegment), so every disposable worktree of a
              # repository is a bank of its own whose memories die with the
              # checkout, and this fleet works out of pooled worktrees.
              # per-project-tagged does not rescue it: despite sharing a name
              # with the hindsight key this replaces it is not one bank with
              # project tags, it writes the per-project bank and reads the shared
              # one alongside it, and nothing writes that shared bank, so it
              # stays empty. `global` is the only mode that accumulates one
              # corpus across repositories, which is what the hindsight setup
              # bought by leaving bankId unset. Provenance survives the move:
              # retained rows carry metadata.cwd (src/mnemopi/state.ts), though
              # recall does not filter on it, so recall is fleet-wide and
              # noisier than a per-project bank would be.
              scoping = lib.mkDefault "global";

              # Recall injects before the first model turn; retain fires once
              # every fourth user turn, counted in src/mnemopi/state.ts against
              # retainEveryNTurns, and again when the session is disposed.
              autoRecall = lib.mkDefault true;
              autoRetain = lib.mkDefault true;
              retainEveryNTurns = lib.mkDefault 4;
              recallLimit = lib.mkDefault 8;
              recallContextTurns = lib.mkDefault 3;
              recallMaxQueryChars = lib.mkDefault 4000;
              injectionTokenLimit = lib.mkDefault 5000;
              debug = lib.mkDefault false;

              # Off upstream and left off. Polyphonic recall is a four-voice
              # fusion, enhanced recall a tiered result cache, proactive linking
              # an episodic-graph write on retain; none of the three calls a
              # model, so what they cost is latency and recall noise rather than
              # tokens. Declared false so enabling one is a deliberate diff.
              polyphonicRecall = lib.mkDefault false;
              enhancedRecall = lib.mkDefault false;
              proactiveLinking = lib.mkDefault false;

              # The model question, settled here rather than inherited.
              #
              # Fact extraction is the only mnemopi operation that reaches a
              # model: consolidation is deterministic and says so
              # (beam/consolidate.ts returns llm_used: 0), and recall, linking
              # and entity extraction are index and regex work. `smol` mode
              # resolves the memory role and its fallback list
              # (src/mnemopi/backend.ts resolveMnemopiProviderOptions), Haiku
              # 5.5 then Sonnet 5.5 above. That is one small completion per
              # four user turns, and it fails open: with no model resolved or
              # no credential, extraction degrades to a heuristic and the
              # transcript is retained regardless.
              llmMode = lib.mkDefault "smol";

              # Embedding is local ONNX inference rather than a provider call:
              # the `en` variant selects BAAI/bge-base-en-v1.5 run through
              # fastembed in a subprocess (src/mnemopi/embed-worker.ts), so
              # recall costs no tokens and needs no key. First use downloads
              # the weights into ~/.omp/cache/fastembed. On x86_64-linux the
              # fastembed runtime is pkgs/by-name/omp-fastembed-runtime, linked
              # where omp looks (fastembedRuntime above); elsewhere omp
              # bun-installs it from the npm registry at first use. Failure
              # degrades recall to FTS; noEmbeddings makes it FTS-only outright.
              embeddingVariant = lib.mkDefault "en";
              noEmbeddings = lib.mkDefault false;
            };
          };

          watchdog = {
            instructions = lib.mkDefault "Shared review baseline for all advisors.";
            advisors = lib.mkDefault [
              {
                name = "Watchdog";
                model = "anthropic/claude-fable-5-2:xhigh";
                instructions = "Continuous duty: wrong-direction detection, missing constraints, hallucinated APIs, plan/todo drift. Prefer concern over nit.";
              }
              {
                name = "Fable";
                model = "anthropic/claude-fable-5-2:xhigh";
                instructions = "Deep-review duty: architectural soundness, subtle correctness, cross-module invariants. Invoked deliberately; be thorough.";
                enabled = false;
              }
            ];
          };

          # The judge's OpenRouter request body (packages/ai/src/judgment/native.ts
          # applies compat.extraBody): only TypeSafe's endpoint OpenRouter lists as
          # zero retention serves it, with no fallback to another provider.
          # When OpenRouter cannot route under it, the judge is skipped rather
          # than sent to the standard endpoint.
          models.providers.openrouter.modelOverrides."typesafe/jev-1.14".compat.extraBody.provider =
            lib.mkDefault
              {
                only = [ "typesafe" ];
                allow_fallbacks = false;
                data_collection = "deny";
                zdr = true;
              };

          # omp through 19.8.6 knows the 5.6 ids only from Anthropic's
          # /v1/models, which states no modalities, limits or prices, so it
          # lists them text-only, without a context window and at zero cost.
          # Delete this block, and the warning below that asks for it, once
          # `omp models ls anthropic --json` shows the same values without
          # it. A model override outranks omp's catalog, so one kept past
          # that point hides upstream's later corrections. `thinking` stays
          # unset because an override replaces the catalog's thinking
          # settings whole.
          models.providers.anthropic.modelOverrides = {
            "claude-opus-5-6" = {
              input = [
                "text"
                "image"
              ];
              contextWindow = 1000000;
              maxTokens = 128000;
              cost = {
                input = 4;
                output = 20;
                cacheRead = 0.2;
                cacheWrite = 5;
              };
            };
            "claude-sonnet-5-6" = {
              input = [
                "text"
                "image"
              ];
              contextWindow = 1000000;
              maxTokens = 128000;
              cost = {
                input = 2;
                output = 10;
                cacheRead = 0.1;
                cacheWrite = 2.5;
              };
            };
          };
        };

        assertions = [
          {
            assertion = lib.hasPrefix "/" relayExtension.directory;
            message = "programs.omp.browserRelay.extension.directory must be an absolute path, got '${relayExtension.directory}'.";
          }
          {
            assertion = !cfg.enable || routingProblems == [ ];
            message =
              "programs.omp model routing (flake.lib.ompModelRouting):\n" + lib.concatLines routingProblems;
          }
        ];

        warnings = lib.optional (cfg.enable && lib.versionOlder "19.8.6" cfg.package.version) ''
          programs.omp: omp ${cfg.package.version} is newer than 19.8.6, the last release without
          claude-opus-5-6 and claude-sonnet-5-6 in its bundled catalog. If `omp models ls
          anthropic --json` shows a context window for both without
          models.providers.anthropic.modelOverrides, delete those two overrides and this
          warning from modules/home/ai/omp/default.nix.
        '';

        home.packages = lib.mkIf cfg.enable [ cfg.package ];

        home.sessionVariables = lib.mkIf cfg.enable { PI_CONFIG_FILES = spotlightOverlay; };

        home.activation.ompBrowserRelayExtension = lib.mkIf (cfg.enable && relayExtension.enable) (
          lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            ompRelayExtensionDir=${lib.escapeShellArg relayExtension.directory}
            # Helium records the realpath of an unpacked extension and derives
            # the extension ID from it, so a symlink into the store would give
            # the extension a new ID on every omp bump.
            if [[ -L $ompRelayExtensionDir ]]; then
              errorEcho "omp: $ompRelayExtensionDir is a symlink but must be a real directory; remove it and activate again"
              exit 1
            fi
            run ${pkgs.coreutils}/bin/mkdir -p "$ompRelayExtensionDir"
            # --checksum without --times leaves identical files untouched, so
            # the browser sees no change when the package did not change.
            run ${lib.getExe pkgs.rsync} --recursive --checksum --delete --perms --chmod=D0755,F0644 \
              ${relayExtension.package}/ "$ompRelayExtensionDir/"
          ''
        );

        home.file = lib.mkMerge [
          (lib.mkIf (cfg.enable && relayNativeHost.enable) (
            lib.listToAttrs (
              map (
                dir:
                lib.nameValuePair "${dir}/NativeMessagingHosts/sh.omp.browser.json" { source = nativeHostManifest; }
              ) relayNativeHost.browserDirectories
            )
          ))
          # optionalAttrs, not mkIf: mkIf would still evaluate the attribute
          # name, and with it homeTarget, where the package is null.
          (lib.optionalAttrs linkFastembedRuntime {
            ${fastembedRuntime.homeTarget}.source = fastembedRuntime;
          })
          (lib.mkIf cfg.enable {
            omp-spotlight-off = {
              target = spotlightOverlay;
              source = yamlFormat.generate "omp-spotlight-off.yml" (routing.spotlightSettingsOf cfg.settings);
            };
            omp-lsp = {
              target = "${cfg.configDir}/lsp.yml";
              source = yamlFormat.generate "omp-lsp.yml" {
                servers = {
                  tombi = {
                    command = "tombi";
                    args = [ "lsp" ];
                    fileTypes = [ ".toml" ];
                    rootMarkers = [
                      ".git"
                      ".jj"
                      "tombi.toml"
                      "Cargo.toml"
                      "pyproject.toml"
                      "flake.nix"
                    ];
                  };
                  markdown-oxide = {
                    command = "markdown-oxide";
                    fileTypes = [
                      ".md"
                      ".markdown"
                    ];
                    rootMarkers = [ ".moxide.toml" ];
                  };
                };
              };
            };
          })
        ];

        # home-manager links only over its own symlinks, so a runtime omp
        # installed itself at this key has to go before checkLinkTargets; the
        # model cache beside it in ~/.omp/cache/fastembed stays.
        home.activation.ompFastembedRuntime = lib.mkIf linkFastembedRuntime (
          lib.hm.dag.entryBefore [ "checkLinkTargets" ] ''
            ompFastembedRuntime="$HOME"/${lib.escapeShellArg fastembedRuntime.homeTarget}
            if [[ -d $ompFastembedRuntime && ! -L $ompFastembedRuntime ]]; then
              verboseEcho "omp: replacing the fastembed runtime omp installed at $ompFastembedRuntime"
              run ${pkgs.coreutils}/bin/rm -rf -- "$ompFastembedRuntime"
            fi
          ''
        );

        managedConfigs = lib.mkIf cfg.enable {
          omp-config = {
            target = "${cfg.configDir}/config.yml";
            format = "yaml";
            settings = cfg.settings;
            appOwned = [
              "setupVersion"
              "dev.autoqaConsent"
            ];
          };
          omp-watchdog = {
            target = "${cfg.configDir}/WATCHDOG.yml";
            format = "yaml";
            settings = cfg.watchdog;
          };
          omp-models = {
            target = "${cfg.configDir}/models.yml";
            format = "yaml";
            settings = cfg.models;
            appOwned = [ "providerIcons" ];
          };
        };
      };
    };
in
{
  flake.modules.homeManager.ai-omp =
    { lib, ... }:
    {
      imports = [ content ];
      # Every key here acts only in interactive sessions; the worker homes
      # import homeManager.omp alone and run omp only over ACP. There
      # crossInstance would only add a prompt line advertising agent://peers,
      # since only the interactive session joins the project's agent mesh.
      programs.omp.settings.task.crossInstance = lib.mkDefault true;
      programs.omp.settings.composer.predictionAlternatives = lib.mkDefault true;
      programs.omp.settings.spelling.autocomplete = lib.mkDefault "smollm";
      programs.omp.settings.tui.screen = lib.mkDefault "fullscreen";
      programs.omp.settings.tui.exitTranscript = lib.mkDefault false;
      # A task the judge finds front-loads its reasoning moves to the plan
      # role (Fable) to plan, then hands back at its first edit to the model
      # and level it started on. A manual /prewalk hands off to the default
      # role (Opus), since "@initial" applies to auto-prewalk only. A prompt
      # the judge splits into independent subtasks reaches the agent with a
      # hidden hint to delegate them in one parallel task call, and act
      # never clicks on its own.
      programs.omp.settings.prewalk.auto = lib.mkDefault "escalate";
      programs.omp.settings.prewalk.from = lib.mkDefault "@plan";
      programs.omp.settings.prewalk.autoTarget = lib.mkDefault "@initial";
      programs.omp.settings.prewalk.into = lib.mkDefault "@default";
      programs.omp.settings.task.autoParallel = lib.mkDefault "on";
      programs.omp.settings.act.enabled = lib.mkDefault "off";
      # Any agent picks a task call's model from the allow list, which names
      # each model by its exact provider/model id. omp grants a listed model
      # only when it is the value of a configured role: Fable is plan's, Opus
      # default's, Sonnet smol's, Haiku tiny's, and Neon the review role's.
      # Neon is on a training provider the terms table
      # (modules/lib/provider-terms.nix) accepts as the review role's own
      # value and as an allow-list entry, so "@review" written elsewhere is
      # still refused; the role's list is empty, so a session on it falls
      # back no further. Homes without this block keep omp's default "off".
      programs.omp.settings.task.perCallModel = lib.mkDefault "on";
      programs.omp.settings.task.perCallModelAllow = lib.mkDefault [
        "anthropic/claude-fable-5-2"
        "anthropic/claude-opus-5-6"
        "anthropic/claude-sonnet-5-6"
        "anthropic/claude-haiku-5-5"
        "google-ai-ultra/gemini-4-neon"
      ];
      programs.omp.settings.modelRoles.review = lib.mkDefault "google-ai-ultra/gemini-4-neon:high";
      programs.omp.settings.retry.fallbackChains.review = lib.mkDefault [ ];
    };
  flake.modules.homeManager.omp = content;

  # The credentials omp holds from interactive /login runs, in
  # auth_credentials of ~/.omp/agent/agent.db; Nix delivers none of them.
  flake.secretRotation.secrets = {
    "outside:omp-openrouter-key-stibnite" = {
      select = "omp's OpenRouter API key on stibnite, issued by OpenRouter's OAuth key exchange at /login and kept in ~/.omp/agent/agent.db; the judge role uses it";
      origin = "issued";
      place = "openrouter";
      procedure = "relogin";
      class = "third-party-key";
    };
    "outside:omp-google-ai-ultra-grant-stibnite" = {
      select = "omp's Google AI Ultra OAuth grant on stibnite, from /login and kept in ~/.omp/agent/agent.db: its refresh token is bound to a DPoP key, and Google ends the grant 7 days after sign-in, so each new /login replaces it. It serves the uses flake.lib.providerTerms.google-ai-ultra accepts (the last entry of the fallback lists, the review role and the per-call model allow list), whose revisit note says when they are reconsidered";
      origin = "issued";
      place = "google-account";
      procedure = "relogin";
      class = "device-bound-grant";
      probe = {
        host = "stibnite";
        database = "/Users/crs58/.omp/agent/agent.db";
      };
    };
    "outside:omp-google-ai-ultra-grant-magnetite-omnigent-cameron" = {
      select = "omp's Google AI Ultra OAuth grant of the omnigent-cameron worker account on magnetite, from /login run through nix run .#omnigent-worker-login -- magnetite cameron omp and kept in /home/omnigent-cameron/.omp/agent/agent.db: device-bound, it ends 7 days after sign-in. It serves the last entry of the worker's fallback lists; while it is missing or lapsed, omp skips that entry";
      origin = "issued";
      place = "google-account";
      procedure = "relogin";
      class = "device-bound-grant";
      probe = {
        host = "magnetite";
        database = "/home/omnigent-cameron/.omp/agent/agent.db";
        python = "/etc/profiles/per-user/omnigent-cameron/bin/python3";
        user = "omnigent-cameron";
      };
    };
  };
}
