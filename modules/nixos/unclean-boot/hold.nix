# Holds `units` after repeated unclean boots until a person releases them.
# unclean-boot.service creates the hold file before any held unit starts, and
# each held unit carries ConditionPathExists=!holdFile, which is a skipped
# start, not a failure, at boot, on socket activation and at a switch. The
# units want unclean-boot.service rather than require it, so a failed record
# neither keeps them stopped nor fails the deploy that repairs it. Nothing
# removes the hold file; the notice names the command that does.
{ config, ... }:
let
  flakeConfig = config;
in
{
  flake.modules.nixos.unclean-boot-hold =
    {
      config,
      lib,
      ...
    }:
    let
      cfg = config.services.uncleanBootHold;
      kinds = [
        "service"
        "socket"
        "timer"
      ];
      kindOf = unit: lib.last (lib.splitString "." unit);
      nameOf = unit: lib.removeSuffix ".${kindOf unit}" unit;
      release = "sudo rm ${cfg.holdFile} && sudo systemctl start ${lib.concatStringsSep " " cfg.units}";
      held = {
        wants = [ "unclean-boot.service" ];
        after = [ "unclean-boot.service" ];
        unitConfig.ConditionPathExists = "!${cfg.holdFile}";
      };
    in
    {
      imports = [ flakeConfig.flake.modules.nixos.unclean-boot ];

      options.services.uncleanBootHold = {
        units = lib.mkOption {
          type = lib.types.listOf (lib.types.strMatching "[A-Za-z0-9@_.:-]+\\.(service|socket|timer)");
          default = [ ];
          example = [
            "worker.socket"
            "worker.service"
          ];
          description = "Units, with their suffix, that do not start while the hold file exists.";
        };
        count = lib.mkOption {
          type = lib.types.ints.between 1 50;
          default = 2;
          description = "Number of unclean shutdowns within `window` after which the hold file is created.";
        };
        window = lib.mkOption {
          type = lib.types.ints.positive;
          default = 3600;
          description = "Length in seconds of the period before a boot in which earlier boots after an unclean shutdown count toward `count`.";
        };
        holdFile = lib.mkOption {
          type = lib.types.strMatching "/var/lib/unclean-boot/[A-Za-z0-9._-]+";
          default = "/var/lib/unclean-boot/hold";
          description = "The hold file. It lives in unclean-boot's state directory, which exists before the units start.";
        };
      };

      config = {
        assertions = [
          {
            assertion = cfg.units != [ ];
            message = "unclean-boot-hold: services.uncleanBootHold.units names no unit to hold.";
          }
        ];

        services.uncleanBoot.guardArgs = [
          "--hold-file"
          cfg.holdFile
          "--count"
          (toString cfg.count)
          "--window"
          (toString cfg.window)
          "--release"
          release
        ];

        systemd = lib.genAttrs (map (k: "${k}s") kinds) (
          attr:
          lib.listToAttrs (
            map (unit: lib.nameValuePair (nameOf unit) held) (
              builtins.filter (unit: "${kindOf unit}s" == attr) cfg.units
            )
          )
        );
      };
    };
}
