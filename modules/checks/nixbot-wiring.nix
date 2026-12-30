# Structural check for nixbot's per-repository wiring.
#
# It guards the secret name transform, a failure mode indistinguishable from
# success by inspection. nixbot derives the systemd credential name it looks a
# repository's secrets up under by substituting ":" and "/" in the
# perRepoSecretFiles key. When that name does not match, the daemon finds no
# secrets and delivers an empty set, and every effect stops at its own
# missing-secret guard. An unwired service does exactly the same. The check
# reads the name off the evaluated unit, so it exercises nixbot's own module
# code rather than a transcription of it.
#
# It also pins the facts that span modules or upstream behaviour:
# - the unit's memory/OOM knob set;
# - the binary-cache uploader set;
# - that the allowlist admits both GitHub repositories;
# - that every declared effect secret is read by some trigger unless it is a
#   signing secret whose holder effect is not yet declared, which the check's
#   output names on every build;
# - that nixbot holds a pull request from a stranger's fork, and evaluates and
#   builds nothing of it unless somebody approves the request. Nobody does: the word holds for
#   all later commits of the request;
# - that nixbot evaluates and builds exactly the systems the flake publishes
#   checks for;
# - that darwin checks are required like every other check, with their
#   derivations unchanged;
# - that nixbot's per-attribute timeout ends before gitea-mq's batch check
#   timeout.
#
# Values set as literals in modules/nixos/nixbot.nix are not restated here.
#
# The repository-root config file is nixbot.toml. nixbot prefers that name over
# the legacy buildbot-nix.toml it also still reads
# (nixbot/nixbot/repo_config.py:17), and nothing reads the legacy name here.
{
  config,
  self,
  lib,
  ...
}:
{
  perSystem =
    { pkgs, system, ... }:
    let
      mkCheck = self.lib.mkStructuralCheck pkgs;
      sortedNames = attrset: lib.naturalSort (builtins.attrNames attrset);

      magnetite = self.nixosConfigurations.magnetite.config;
      nixbot = magnetite.services.nixbot;

      # LoadCredential entries are "<name>:<source path>". The name never
      # contains a colon, because the transform that builds it replaces every
      # colon in the repository key, so the first field is exact. Keeping only
      # the name also keeps the oracle free of activation-time paths.
      credentialName = entry: builtins.head (lib.splitString ":" entry);
      effectsCredentialNames = lib.naturalSort (
        builtins.filter (lib.hasPrefix "effects-secret__") (
          map credentialName magnetite.systemd.services.nixbot.serviceConfig.LoadCredential
        )
      );

      # Every memory/OOM property the evaluated unit carries, by name. This is
      # the regulator for a deliberately near-empty set. MemoryHigh is in it,
      # because it throttles and never kills. The others stay out, because
      # MemoryMax or any OOM* knob would move the OOM domain off nixbot's
      # delegated eval leaf onto the whole service and put the daemon itself in
      # the kernel's victim pool. The match is by name, so an
      # unrelated hardening property such as MemoryDenyWriteExecute would also
      # be matched here and has to be admitted deliberately.
      nixbotUnit = magnetite.systemd.services.nixbot.serviceConfig;
      memoryAndOomKnobs = lib.naturalSort (
        builtins.filter (n: lib.hasInfix "Memory" n || lib.hasInfix "OOM" n) (builtins.attrNames nixbotUnit)
      );

      # nixbot's own repository filter, transcribed with its citation so the
      # selection can be asserted rather than described. It takes the topic
      # first and then the allowlists; only the allowlist stage is modelled
      # here, because a forge topic is not visible to evaluation.
      owner = fullName: builtins.head (lib.splitString "/" fullName);

      # nixbot/nixbot/forge/base.py:128-141. The two allowlists are OR'd.
      nixbotAdmits =
        fullName:
        let
          f = nixbot.github;
        in
        (f.userAllowlist == null && f.repoAllowlist == null)
        || (f.userAllowlist != null && builtins.elem (owner fullName) f.userAllowlist)
        || (f.repoAllowlist != null && builtins.elem fullName f.repoAllowlist);

      # gitea-mq's checkTimeout in seconds, from its "<n>h", "<n>m" or "<n>s"
      # form; null for any other form, which fails the comparison below.
      durationSeconds =
        text:
        let
          m = builtins.match "([0-9]+)([hms])" text;
          unit = {
            h = 3600;
            m = 60;
            s = 1;
          };
        in
        if m == null then null else lib.toInt (builtins.head m) * unit.${builtins.elemAt m 1};
      queueCheckTimeout = durationSeconds magnetite.services.gitea-mq.checkTimeout;

      # A declared secret no trigger reads is admitted only while it is a
      # flake.lib.effectSigningSecrets row whose holder effect is undeclared.
      # Meanwhile the registry's guard keeps every other effect and trigger
      # from reading it, and declaring the holder ends the exemption.
      effectSecretUse =
        {
          declared,
          effects,
          signing ? self.lib.effectSigningSecrets,
        }:
        let
          read = lib.unique (
            lib.concatMap (
              entry:
              lib.concatMap (trigger: trigger.secrets) (
                builtins.filter (trigger: trigger != null) (builtins.attrValues entry.triggers)
              )
            ) (builtins.attrValues effects)
          );
          unread = lib.subtractLists read declared;
          readUndeclared = lib.subtractLists declared read;
          awaitingHolder = builtins.filter (
            name: awaitable name && !(effects ? ${signing.${name}.effect})
          ) declared;
          awaitable = name: (signing.${name} or null) != null;
        in
        {
          actual = {
            unreadDeclaredSecrets = lib.naturalSort unread;
            readUndeclaredSecrets = lib.naturalSort readUndeclared;
          };
          expected = {
            unreadDeclaredSecrets = lib.naturalSort awaitingHolder;
            readUndeclaredSecrets = [ ];
          };
          findings =
            map (
              name:
              if awaitable name then
                "${name} is declared and no trigger reads it, but its holder effect ${signing.${name}.effect} is declared"
              else
                "${name} is declared and no trigger reads it, and it is no signing secret awaiting its holder effect"
            ) (lib.naturalSort (lib.subtractLists awaitingHolder unread))
            ++ map (name: "${name} is read by a trigger but not declared") (lib.naturalSort readUndeclared);
        };
      effectSecrets = effectSecretUse {
        declared = builtins.attrNames self.lib.vanixietsEffectSecrets;
        effects = config.vanixiets.effects;
      };
      exemptSecrets = effectSecrets.expected.unreadDeclaredSecrets;

      # Negative controls of effectSecretUse, run on fixtures beside the live
      # registry: each must yield exactly its stated findings and exemptions.
      readingOnMain = secrets: { triggers.main = { inherit secrets; }; };
      secretRuleCase =
        declared: effects:
        let
          use = effectSecretUse {
            inherit declared effects;
            signing = {
              HELD_SIGNING_KEY = {
                effect = "holder";
                trigger = "main";
              };
              UNHELD_SIGNING_KEY = null;
            };
          };
        in
        {
          inherit (use) findings;
          exempt = use.expected.unreadDeclaredSecrets;
        };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        nixbot-wiring.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        nixbot-wiring = mkCheck {
          name = "nixbot-wiring";
          report = "exempt effect secrets, declared before their holder effect: ${
            if exemptSecrets == [ ] then "none" else lib.concatStringsSep ", " exemptSecrets
          }";
          actual = {
            effectsCredentialNames = effectsCredentialNames;
            memoryAndOomKnobs = memoryAndOomKnobs;

            # Secrets go to one repository each, and no owner is allowed as a
            # whole: whoever may create a repository there could have it built.
            sharedSecretHolders = self.lib.nixbotSharedSecretHolders (
              builtins.attrNames nixbot.effects.perRepoSecretFiles
            );
            sharedSecretHoldersPlanted = self.lib.nixbotSharedSecretHolders [
              "github:owner/repository"
              "github:owner/*"
              "github:*"
              "*"
            ];
            ownersAllowedAsAWhole = nixbot.github.userAllowlist;

            # Every declared effect secret is read by some trigger of some
            # effect, bar the exempt signing secrets, and every secret a
            # trigger reads is declared, so the composed file holds nothing no
            # effect uses.
            inherit (effectSecrets.actual) unreadDeclaredSecrets readUndeclaredSecrets;
            effectSecretFindings = effectSecrets.findings;
            effectSecretRuleControls = {
              unreadOutsideTable = secretRuleCase [ "GITHUB_TOKEN" "UNREAD_TOKEN" ] {
                release = readingOnMain [ "GITHUB_TOKEN" ];
              };
              unreadWithHolderDeclared = secretRuleCase [ "HELD_SIGNING_KEY" ] {
                holder = readingOnMain [ ];
              };
              unreadAwaitingHolder = secretRuleCase [ "HELD_SIGNING_KEY" ] {
                release = readingOnMain [ ];
              };
              unreadWithoutHolder = secretRuleCase [ "UNHELD_SIGNING_KEY" ] {
                release = readingOnMain [ ];
              };
              readUndeclared = secretRuleCase [ ] { release = readingOnMain [ "GITHUB_TOKEN" ]; };
            };

            # Admitted is not built: these projects are disabled
            # (flake.lib.nixbotProjects) and keep their record by staying listed.
            nixbotAdmitsVanixiets = nixbotAdmits "cameronraysmith/vanixiets";
            nixbotAdmitsVanixietsAtSciexp = nixbotAdmits "sciexp/vanixiets";
            nixbotAdmitsIronstar = nixbotAdmits "sciexp/ironstar";
            nixbotAdmitsKinestar = nixbotAdmits "sciexp/kinestar";
            nixbotAdmitsTotum = nixbotAdmits "sciexp/totum";

            # A public repository gets pull requests from anyone. Only a branch
            # in the repository itself, a robot's included, and a fork of
            # somebody who may write there are built without a person's word.
            inherit (nixbot) prApproval;

            # Binary-cache upload is nixbot's uploader set since upstream's
            # niks3 integration stopped emitting a per-attribute post-build
            # step and started registering a whole-closure uploader instead
            # (Mic92/nixbot cb0e0719, nixosModules/niks3.nix:40). An empty
            # uploader set is a service that builds correctly and uploads
            # nothing, which is indistinguishable from success by inspection.
            # That the set is not empty is therefore asserted on its own line
            # rather than left to fall out of a structural diff of the names.
            # legacyPostBuildStepNames catches the inverse regression:
            # postBuildSteps still exists upstream and unaliased, so something
            # re-introducing a post-build step in place of an uploader would
            # otherwise be silent.
            uploadsSomewhere = nixbot.uploaders != [ ];
            uploaderNames = map (uploader: uploader.name) nixbot.uploaders;
            uploaderCommandsNonEmpty = lib.all (uploader: uploader.command != [ ]) nixbot.uploaders;
            legacyPostBuildStepNames = map (step: step.name) nixbot.postBuildSteps;

            # The flake publishes checks for flake.lib.gatedSystems alone
            # (modules/systems.nix), and nixbot narrows "checks" to its
            # evalSystems; the two must name the same systems, so that every
            # published check set is gated and none is left unbuilt.
            publishedSystemsAreEvaluated = sortedNames self.checks == lib.naturalSort nixbot.evalSystems;
            publishedSystemsAreBuilt = sortedNames self.checks == lib.naturalSort nixbot.buildSystems;

            # Darwin checks are required: none carries hercules-ci's
            # ignoreFailure, which nixbot reads per job to keep a failure out
            # of the build's status (nixbot/nixbot/nix/apply.nix:6). Such a
            # modifier is applied set-wide by one mapAttrs, so the names and
            # one representative per system prove it without forcing all
            # darwin derivations here.
            darwinCheckNamesUnchanged =
              sortedNames self.checks.aarch64-darwin == sortedNames config.allSystems.aarch64-darwin.checks;
            darwinRepresentative =
              let
                check = self.checks.aarch64-darwin.jj-pr-tags-rehearsal;
              in
              {
                ignoreFailure = check ? ignoreFailure;
                sameDerivation =
                  check.drvPath == config.allSystems.aarch64-darwin.checks.jj-pr-tags-rehearsal.drvPath;
              };
            linuxRepresentativeIgnoreFailure = self.checks.x86_64-linux.jj-pr-tags-rehearsal ? ignoreFailure;

            # An attribute stuck past nixbot's timeout fails as itself only
            # if the timeout ends it before gitea-mq gives up on the whole
            # batch (Mic92/nixbot executor.py:935-962 against gitea-mq's
            # checkTimeout). An attribute that takes 2955 s, as the longest
            # successful one did over the 30 days before the timeout was set,
            # must not be cut.
            buildTimeoutBelowQueueTimeout =
              queueCheckTimeout != null && nixbot.buildTimeout < queueCheckTimeout;
            buildTimeoutAboveLongestSuccess = nixbot.buildTimeout > 2955;
          };
          expected = {
            # The secrets file of each repository whose effects run is wired
            # to nixbot's convention, so nixbot loads a credential for it and
            # the effects do not stop at a missing-secret guard.
            effectsCredentialNames = [
              "effects-secret__github_colon_sciexp_slash_orbifold"
            ];
            memoryAndOomKnobs = [ "MemoryHigh" ];
            sharedSecretHolders = [ ];
            sharedSecretHoldersPlanted = [
              "github:owner/*"
              "github:*"
              "*"
            ];
            ownersAllowedAsAWhole = null;
            inherit (effectSecrets.expected) unreadDeclaredSecrets readUndeclaredSecrets;
            effectSecretFindings = [ ];
            effectSecretRuleControls = {
              unreadOutsideTable = {
                findings = [
                  "UNREAD_TOKEN is declared and no trigger reads it, and it is no signing secret awaiting its holder effect"
                ];
                exempt = [ ];
              };
              unreadWithHolderDeclared = {
                findings = [
                  "HELD_SIGNING_KEY is declared and no trigger reads it, but its holder effect holder is declared"
                ];
                exempt = [ ];
              };
              unreadAwaitingHolder = {
                findings = [ ];
                exempt = [ "HELD_SIGNING_KEY" ];
              };
              unreadWithoutHolder = {
                findings = [
                  "UNHELD_SIGNING_KEY is declared and no trigger reads it, and it is no signing secret awaiting its holder effect"
                ];
                exempt = [ ];
              };
              readUndeclared = {
                findings = [ "GITHUB_TOKEN is read by a trigger but not declared" ];
                exempt = [ ];
              };
            };
            nixbotAdmitsVanixiets = true;
            nixbotAdmitsVanixietsAtSciexp = true;
            nixbotAdmitsIronstar = true;
            nixbotAdmitsKinestar = true;
            nixbotAdmitsTotum = true;
            prApproval = {
              enable = true;
              trustedAssociations = [
                "OWNER"
                "MEMBER"
                "COLLABORATOR"
              ];
            };
            uploadsSomewhere = true;
            uploaderNames = [ "niks3" ];
            uploaderCommandsNonEmpty = true;
            legacyPostBuildStepNames = [ ];
            publishedSystemsAreEvaluated = true;
            publishedSystemsAreBuilt = true;
            darwinCheckNamesUnchanged = true;
            darwinRepresentative = {
              ignoreFailure = false;
              sameDerivation = true;
            };
            linuxRepresentativeIgnoreFailure = false;
            buildTimeoutBelowQueueTimeout = true;
            buildTimeoutAboveLongestSuccess = true;
          };
        };
      };
    };
}
