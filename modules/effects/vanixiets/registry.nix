# vanixiets herculesCI effects as data, and the one interpreter that runs them.
#
# An effect carries no behaviour of its own: each entry names a program whose
# behaviour a rehearsal check exercises, and the only code between nixbot and
# that program is the script rendered here, which checks.effects-interpreter
# runs. An entry declares what every run shares (program, rehearsals) and,
# per trigger, how that run is invoked and which secrets it holds:
#
#   main              herculesCI.onPush.default.outputs.effects.<name>
#   pullRequest       herculesCI.onEvent.pull_request.<name>
#   pullRequestClosed herculesCI.onEvent.pull_request_closed.<name>
#   buildFinished     herculesCI.onEvent.build_finished.<name>
#   schedule          herculesCI.onSchedule.<name>.outputs.effects.<name>
#
# nixbot evaluates onEvent from the default branch whatever pull request the
# event is about. It delivers pull_request once a pull request head built green,
# and pull_request_closed on close or merge of any pull request it built.
# See Mic92/nixbot docs/EFFECTS.md "Events"; nixbot/nixbot/service.py:271-311.
#
# build_finished covers any finished build, not just successful main builds.
# Its effect code comes from the default branch; event data and build artifacts
# remain untrusted. `when.branches` matches the pushed branch, also when the
# push shares a build another branch's push made; upstream nixbot matches that
# build's branch instead (modules/nixos/nixbot-pushed-branch.patch). At nixbot
# 2626aa2, `when` is scheduler delivery metadata, not a shell guard.
# Branch/status filters select builds, not authorized actors.
# Who may build at all is nixbot's CI approval (modules/nixos/nixbot.nix
# prApproval), which holds an outside pull request until a maintainer approves
# it. A credentialed trigger relies on that, since `when.permission` is
# satisfied by max(actor, PR author) and bots such as renovate report no level.
#
# schedule runs from nixbot's schedule sweep at each `when` occurrence (UTC),
# or by hand with `nbo schedule run <name> <name>`, evaluated and run from the
# default branch's tip (nixbot/nixbot/schedule_runner.py). The schedule and
# its one effect are both named after the entry. Every
# build of a commit checks each of its schedules, and each is evaluated in a
# process of its own, all at once, so a schedule adds about 450 MB of
# evaluation to every pull request.
#
# nixbot ignores `lock` on a schedule: a run never overlaps an earlier run of
# the same schedule, but it can overlap a main or event run of the same
# effect. A scheduled program must therefore be safe beside itself. A schedule's
# identity token would say `schedule`, never a push to main, so it gets neither
# the main-only guard nor an audience; `checkout` requests nixbot's pushable
# checkout of that tip.
#
# The rendered script, in order:
# - for main, runs the effectRunContext guard, which ends any run that is not a
#   push to main before a secret is read;
# - exports each secret the trigger declares from $HERCULES_CI_SECRETS_JSON,
#   failing on the first one absent, null or empty;
# - execs the program with the trigger's arguments, and for main `--rev <rev>`.
#
# Every kind other than main runs unguarded and without `--rev`.
#
# nixbot enforces hercules-ci secretsMap semantics: only the destinations named
# in the map are written into $HERCULES_CI_SECRETS_JSON, and mkEffect declares
# an empty map when none is given, which grants nothing. The map is therefore
# derived from each trigger's `secrets` and `forgeToken`, so a run can read
# exactly what its trigger declares and never another trigger's secrets. A
# pull request run of a program whose main run holds a write credential
# therefore receives none of it.
#
# Rehearsals are effect inputs that nothing runs. On pull requests and
# merge-queue batches nixbot builds the inputs of every onPush, onEvent and
# onSchedule effect without running the effects
# (nixbot/nixbot/effect_checks.py), which makes each rehearsal part of the
# pre-merge nixbot/effects gate.
#
# A signing secret decides what its verifiers trust. Each row of
# signingSecrets, exported as flake.lib.effectSigningSecrets, names the one
# effect and trigger that may declare its secret, or null for none. Any other
# entry or trigger that names the secret fails evaluation of every herculesCI
# output, naming the entry. DEPLOY_SIGNING_KEY has no holder, because a key an
# effect holds signs without a person, and a release to the converging hosts is a
# person's signature. checks.nixbot-wiring reads the same table to admit a
# declared signing secret that no trigger reads while its holder effect is not
# declared.
{
  config,
  inputs,
  lib,
  withSystem,
  ...
}:
let
  inherit (lib) types;

  runContext = config.flake.lib.effectRunContext;
  secretNames = builtins.attrNames config.flake.lib.vanixietsEffectSecrets;

  triggerModule = {
    options = {
      args = lib.mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Literal arguments passed to the program.";
      };
      lock = lib.mkOption {
        type = types.str;
        description = ''
          nixbot lock name; runs sharing one are serialised across builds and
          trigger kinds, except scheduled runs, which nixbot starts without
          any lock. `{pr}` expands to the pull request number.
        '';
      };
      secrets = lib.mkOption {
        type = types.listOf (types.enum secretNames);
        default = [ ];
        description = "flake.lib.vanixietsEffectSecrets entries exported to this run's environment.";
      };
      forgeToken = lib.mkOption {
        type = types.bool;
        default = false;
        description = "Export nixbot's forge token for this run as GITHUB_FORGE_TOKEN.";
      };
    };
  };

  triggerOption =
    description:
    lib.mkOption {
      type = types.nullOr (types.submodule triggerModule);
      default = null;
      inherit description;
    };

  finishedTriggerModule = {
    imports = [ triggerModule ];
    options.when = lib.mkOption {
      default = { };
      description = "nixbot build_finished delivery conditions; enforced by the scheduler, not the effect shell.";
      type = types.submodule {
        options = {
          permission = lib.mkOption {
            type = types.nullOr (
              types.enum [
                "read"
                "write"
                "admin"
              ]
            );
            default = null;
            description = "Minimum actor or PR author permission; an absent actor/author does not qualify.";
          };
          branches = lib.mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "Branch globs selecting builds, not an authorization boundary.";
          };
          status = lib.mkOption {
            type = types.listOf types.str;
            default = [ ];
            description = "Build statuses selecting deliveries, not an authorization boundary.";
          };
          transition = lib.mkOption {
            type = types.nullOr (
              types.enum [
                "broke"
                "fixed"
              ]
            );
            default = null;
            description = "Build status transition required for delivery.";
          };
        };
      };
    };
  };

  scheduleTriggerModule = {
    imports = [ triggerModule ];
    options = {
      when = lib.mkOption {
        default = { };
        description = ''
          UTC times of the occurrences, as hercules-ci-effects' onSchedule
          `when`: every field that is set must hold. Null and empty fields are
          dropped before they reach that option.
        '';
        type = types.submodule {
          options = {
            minute = lib.mkOption {
              type = types.nullOr (types.ints.between 0 59);
              default = null;
              description = "Minute of the hour; null lets the scheduler pick one.";
            };
            hour = lib.mkOption {
              type = types.nullOr (
                types.either (types.ints.between 0 23) (types.listOf (types.ints.between 0 23))
              );
              default = null;
              description = "Hour or hours of the day; null for every hour.";
            };
            dayOfWeek = lib.mkOption {
              type = types.listOf (
                types.enum [
                  "Mon"
                  "Tue"
                  "Wed"
                  "Thu"
                  "Fri"
                  "Sat"
                  "Sun"
                ]
              );
              default = [ ];
              description = "Days of the week; empty for every day.";
            };
            dayOfMonth = lib.mkOption {
              type = types.listOf (types.ints.between 0 31);
              default = [ ];
              description = "Days of the month; empty for every day.";
            };
          };
        };
      };
      checkout = lib.mkOption {
        type = types.bool;
        default = false;
        description = "Request nixbot's pushable checkout of the default branch's tip (`__nixbot_effect_checkout`).";
      };
    };
  };

  entryModule = {
    options = {
      enable = lib.mkOption {
        type = types.bool;
        default = true;
        description = "Whether nixbot is given the effect. Its program and rehearsals stay checked either way.";
      };
      program = lib.mkOption {
        type = types.pathInStore;
        description = "Executable the effect execs, normally a flake app's program.";
      };
      rehearsals = lib.mkOption {
        type = types.nonEmptyListOf types.package;
        description = "Checks exercising the program; built by the pre-merge gate.";
      };
      triggers = {
        main = triggerOption "Run on nixbot's onPush for main, behind the main-only guard, with `--rev <rev>` appended.";
        pullRequest = triggerOption "Run as a nixbot onEvent pull_request effect.";
        pullRequestClosed = triggerOption "Run as a nixbot onEvent pull_request_closed effect.";
        buildFinished = lib.mkOption {
          type = types.nullOr (types.submodule finishedTriggerModule);
          default = null;
          description = "Run as a nixbot onEvent build_finished effect, without the main-only guard or appended revision.";
        };
        schedule = lib.mkOption {
          type = types.nullOr (types.submodule scheduleTriggerModule);
          default = null;
          description = "Run as the nixbot onSchedule effect named after the entry, without the main-only guard or appended revision.";
        };
      };
    };
  };

  # Pure, so checks.effects-interpreter renders its synthetic entries with the
  # function the interpreter uses. `kind` is a `triggers` attribute name.
  renderEffectScript =
    { rev }:
    kind: entry:
    let
      trigger = entry.triggers.${kind};
      main = kind == "main";
      argv =
        trigger.args
        ++ lib.optionals main [
          "--rev"
          rev
        ];
      exportSecret = name: path: ''
        if ! ${name}="$(jq -er ${lib.escapeShellArg "${path} | select(type == \"string\" and . != \"\")"} "$HERCULES_CI_SECRETS_JSON")"; then
          echo "error: ${name} missing from \$HERCULES_CI_SECRETS_JSON" >&2
          exit 1
        fi
        export ${name}
      '';
    in
    ''
      set -euo pipefail
      ${lib.optionalString main runContext.mainOnlyGuard}
      ${lib.concatMapStrings (name: exportSecret name ".${name}.data.value") trigger.secrets}
      ${lib.optionalString trigger.forgeToken (
        exportSecret "GITHUB_FORGE_TOKEN" ".GITHUB_FORGE_TOKEN.data.token"
      )}
      exec ${lib.escapeShellArgs ([ entry.program ] ++ argv)}
    '';

  # Pure, so checks.effects-interpreter pins the map every registry trigger
  # receives with the function mkEffect uses.
  secretsMapFor =
    trigger:
    lib.genAttrs trigger.secrets lib.id
    // lib.optionalAttrs trigger.forgeToken { GITHUB_FORGE_TOKEN.type = "GitToken"; };

  presentFields = lib.filterAttrs (_: value: value != null && value != [ ]);

  mkEffect =
    kind: rev: name: entry:
    let
      trigger = entry.triggers.${kind};
      main = kind == "main";
    in
    withSystem "x86_64-linux" (
      { pkgs, ... }:
      (inputs.hercules-ci-effects.lib.withPkgs pkgs).mkEffect (
        {
          inherit name;
          inherit (trigger) lock;
          inputs = [
            pkgs.jq
          ]
          ++ lib.optionals main [
            pkgs.coreutils
            pkgs.curl
          ]
          ++ entry.rehearsals;
          secretsMap = secretsMapFor trigger;
          effectScript = renderEffectScript { inherit rev; } kind entry;
        }
        // lib.optionalAttrs (kind == "buildFinished") {
          passthru.when = presentFields trigger.when;
        }
        // lib.optionalAttrs (kind == "schedule") {
          __nixbot_effect_checkout = trigger.checkout;
        }
        // lib.optionalAttrs main {
          # Declaring an audience is what makes nixbot expose the identity
          # endpoint the guard reads. A JSON-array string: a nix list would
          # serialise space-separated, which nixbot rejects.
          idTokenAudiences = builtins.toJSON [ runContext.audience ];
        }
      )
    );

  effectsFor =
    kind: rev:
    lib.mapAttrs (mkEffect kind rev) (
      lib.filterAttrs (_: entry: entry.enable && entry.triggers.${kind} != null) config.vanixiets.effects
    );

  requireTrigger =
    name: entry:
    if lib.any (trigger: trigger != null) (builtins.attrValues entry.triggers) then
      entry
    else
      throw "vanixiets.effects.${name}: declares no trigger; set at least one of triggers.{main,pullRequest,pullRequestClosed,buildFinished,schedule}";

  signingSecrets = {
    DEPLOY_SIGNING_KEY = null;
  };
  # Pure, so checks.effects-interpreter judges a fixture table with a holder.
  requireSigningSecretHolders =
    table: name: entry:
    lib.foldlAttrs (
      checked: secret: holder:
      let
        naming = lib.filter (
          kind: entry.triggers.${kind} != null && lib.elem secret entry.triggers.${kind}.secrets
        ) (builtins.attrNames entry.triggers);
      in
      if naming == [ ] || holder != null && name == holder.effect && naming == [ holder.trigger ] then
        checked
      else
        throw "vanixiets.effects.${name}: ${secret} is declared by its triggers ${lib.concatStringsSep ", " naming}, but ${
          if holder == null then
            "no effect may hold it"
          else
            "only ${holder.effect}'s ${holder.trigger} trigger may hold it"
        }"
    ) entry table;
in
{
  options.vanixiets.effects = lib.mkOption {
    type = types.attrsOf (types.submodule entryModule);
    default = { };
    apply = lib.mapAttrs (
      name: entry: requireSigningSecretHolders signingSecrets name (requireTrigger name entry)
    );
    description = "vanixiets herculesCI effects, interpreted into herculesCI outputs.";
  };

  config = {
    flake.lib.vanixietsEffectScript = renderEffectScript;
    flake.lib.vanixietsEffectSecretsMap = secretsMapFor;
    flake.lib.effectSigningSecrets = signingSecrets;
    flake.lib.requireEffectSigningSecretHolders = requireSigningSecretHolders;

    herculesCI = herculesCI: {
      # nixbot runs every onPush effect on every tag push too (Mic92/nixbot docs/EFFECTS.md "Tag pushes").
      onPush.default.outputs.effects = lib.optionalAttrs (herculesCI.config.repo.tag == null) (
        effectsFor "main" herculesCI.config.repo.rev
      );
      onEvent.pull_request = effectsFor "pullRequest" null;
      onEvent.pull_request_closed = effectsFor "pullRequestClosed" null;
      onEvent.build_finished = effectsFor "buildFinished" null;
      onSchedule = lib.mapAttrs (name: effect: {
        when = presentFields config.vanixiets.effects.${name}.triggers.schedule.when;
        outputs.effects.${name} = effect;
      }) (effectsFor "schedule" null);
    };
  };
}
