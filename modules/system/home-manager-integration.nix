# The home-manager integration of every NixOS and darwin host, generated from
# the host's user attachments (flake.fleet.hosts.<host>.users,
# lib/host-users.nix): one home per attachment, the secret bridge (NixOS), and
# nix-darwin's admin account, the attached accounts' uids and the
# activation-time comparison of every recorded account's uid with that
# account's real uid (darwin). The recorded accounts are the attachments and
# whatever other aspects add, such as darwin/test-accounts.nix's test
# accounts.
#
# Each host imports home-manager's own module at machine level, beside this
# aspect; importing it from the clan user services duplicated catppuccin's
# imports when clan deploys.
#
# flake.lib.homeFlake is the one `flake` value a home receives. It reaches a
# home only through that home's own `_module.args.flake`, set by what composes
# it: this aspect for host homes, flake.lib.mkHome for standalone homes, and
# the omnigent-worker aspect, with a restricted value, for worker homes. A
# host-wide `home-manager.extraSpecialArgs.flake` would shadow every one of
# them (specialArgs take precedence over `_module.args`), so the aspect asserts
# there is none. It never forces or replaces extraSpecialArgs, which also
# carries home-manager's own nixosConfig/darwinConfig.
{
  config,
  inputs,
  lib,
  ...
}:
let
  flakeConfig = config;
  inherit (config.flake.lib) hosts homeFlake;

  integration =
    class:
    { config, lib, ... }:
    let
      inherit (config.networking) hostName;
      attachments = config.home-manager-integration.attachments;
      accounts = lib.attrNames attachments;
      admins = lib.filter (account: attachments.${account}.admin) accounts;
      recorded = config.home-manager-integration.recordedUids;
    in
    {
      options.home-manager-integration.attachments = lib.mkOption {
        type = lib.types.raw;
        internal = true;
        default = (hosts.${hostName} or { users = { }; }).users;
        defaultText = lib.literalExpression "flake.fleet.hosts.\${networking.hostName}.users";
        description = "The host's user attachments; a fixture without a registry entry sets its own.";
      };

      options.home-manager-integration.uidPreflight = lib.mkOption {
        type = lib.types.lines;
        internal = true;
        readOnly = true;
        description = "The activation-time comparison of each recorded account's uid with its record (darwin; empty on NixOS).";
      };

      options.home-manager-integration.recordedUids = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              uid = lib.mkOption {
                type = lib.types.ints.positive;
                description = "The uid the account must have.";
              };
              record = lib.mkOption {
                type = lib.types.str;
                description = "The option path of the record the uid comes from, named in a mismatch.";
              };
            };
          }
        );
        internal = true;
        default = { };
        description = "The accounts uidPreflight compares, keyed by account name: on darwin every attachment, with its record flake.fleet.hosts.<host>.users.<account>.uid, and what other aspects add.";
      };

      config = lib.mkMerge [
        {
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            # Back up conflicting files instead of failing.
            backupFileExtension = "before-home-manager";
            # Every home's packages in one sorted order (system/package-order.nix).
            sharedModules = [ flakeConfig.flake.modules.homeManager.package-order ];
            # The pair's overrides are imported after the person's modules,
            # the class's home parts (darwin), the parts the attachment's
            # fields select (flake.attachmentFieldParts) and the attachment's
            # extra imports.
            users = lib.mapAttrs (account: attachment: {
              imports =
                flakeConfig.flake.users.${account}.modules
                ++ lib.optionals (class == "darwin") (
                  map (name: flakeConfig.flake.modules.homeManager.${name}) flakeConfig.flake.darwinHomeParts
                )
                ++ lib.concatLists (
                  lib.mapAttrsToList (
                    field: parts: lib.optionals ((attachment.${field} or null) != null) (parts attachment.${field})
                  ) flakeConfig.flake.attachmentFieldParts
                )
                ++ attachment.extraImports
                ++ [ attachment.overrides ];
              _module.args.flake = homeFlake;
            }) attachments;
          };

          assertions = [
            {
              assertion = !(config.home-manager.extraSpecialArgs ? flake);
              message = "home-manager-integration: home-manager.extraSpecialArgs.flake is set on ${hostName}; it would shadow each home's own `flake` (flake.lib.homeFlake, or the omnigent worker's restricted value). Remove it.";
            }
          ];
        }
        (lib.optionalAttrs (class == "nixos") {
          hm-sops-bridge.users = lib.genAttrs (lib.filter (
            account: attachments.${account}.sopsBridge
          ) accounts) (_: { });
          # Clan allocates NixOS uids; there is nothing to compare.
          home-manager-integration.uidPreflight = "";
        })
        (lib.optionalAttrs (class == "darwin") {
          # nix-darwin's admin account, never inferred from the primary user.
          system.primaryUser = lib.mkIf (admins != [ ]) (lib.head admins);
          users.users = lib.mapAttrs (_: attachment: { inherit (attachment) uid; }) attachments;
          home-manager-integration.recordedUids = lib.mapAttrs (account: attachment: {
            inherit (attachment) uid;
            record = "flake.fleet.hosts.${hostName}.users.${account}.uid";
          }) attachments;

          # nix-darwin warns about and skips an existing account whose uid is
          # not users.users.<a>.uid, and activation succeeds. This comparison
          # runs first in `activate` (preActivation, under set -e, before
          # nix-darwin's checks and every step that changes the Mac; also under
          # `darwin-rebuild check`, not in the boot-time activate-system
          # daemon) and fails on every recorded account that exists with
          # another uid. An absent account passes: nix-darwin creates it with
          # the recorded uid. String comparison, so a non-numeric `id` output
          # is a mismatch. Order 600: after deploy-record's mkBefore read of
          # /run/current-system (system/deploy-record.nix), which changes
          # nothing, and before nix-darwin's own preActivation text at the
          # default priority, which removes a leftover /var/lib/linux-builder.
          # checks.x86_64-linux.darwin-uid-preflight runs this text under a
          # stub `id`.
          home-manager-integration.uidPreflight = ''
            # home-manager-integration: each recorded account's uid against its record
            uidMismatches=()
            ${lib.concatMapStringsSep "\n" (
              account:
              let
                uid = toString recorded.${account}.uid;
              in
              ''
                u=$(id -u ${lib.escapeShellArg account} 2>/dev/null) || u=
                if [[ -n "$u" && "$u" != ${uid} ]]; then
                  uidMismatches+=(${lib.escapeShellArg "${hostName}: account ${account} has uid "}"$u"${lib.escapeShellArg ", recorded ${uid} at ${recorded.${account}.record}"})
                fi''
            ) (lib.attrNames recorded)}
            if (( ''${#uidMismatches[@]} )); then
              printf >&2 '\e[1;31merror: a recorded account has a uid other than its record, aborting activation\e[0m\n'
              printf >&2 '  %s\n' "''${uidMismatches[@]}"
              printf >&2 'Correct the record in modules/lib/host-users.nix or modules/lib/test-accounts.nix, or the account, and deploy again.\n'
              exit 1
            fi
          '';
          system.activationScripts.preActivation.text = lib.mkOrder 600 config.home-manager-integration.uidPreflight;
        })
      ];
    };
in
{
  options.flake.darwinHomeParts = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Home-manager modules every attached home on a darwin host imports, by flake.modules.homeManager name; each feature contributes its own name.";
  };

  options.flake.attachmentFieldParts = lib.mkOption {
    type = lib.types.attrsOf (lib.types.functionTo (lib.types.listOf lib.types.raw));
    default = { };
    description = "Home modules an attachment field selects, keyed by the field's name: each function maps a non-null field value to the modules every home of such an attachment imports, after the class home parts and before extraImports. Each feature contributes its own field's entry.";
  };

  config.flake = {
    lib.homeFlake = config.flake // {
      inherit inputs;
    };

    modules.nixos.home-manager-integration = integration "nixos";
    modules.darwin.home-manager-integration = integration "darwin";
  };
}
