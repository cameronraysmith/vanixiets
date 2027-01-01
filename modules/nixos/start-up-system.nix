# start-up-system: the system that this host starts from, in a file that every
# service can read. A release that is not accepted leaves the former one there,
# so a service that must not change its data before that asks whether the system
# in the file has it.
#
# It reads what GRUB starts and not the system profile, which names a new system
# before the boot loader's file does. GRUB's installer keeps /boot/grub to root
# and replaces the file by a rename. /boot is synced first, so that a power cut
# after the answer finds the same entry.
# checks.x86_64-linux.start-up-system runs it on files of a fixture.
{ lib, ... }:
let
  directory = "/run/start-up-system";

  reader =
    pkgs:
    {
      entries ? "/boot/grub/grub.cfg",
      out ? "${directory}/path",
      store ? builtins.storeDir,
    }:
    pkgs.writeShellApplication {
      name = "start-up-system";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.gnugrep
      ];
      text = ''
        entries=${lib.escapeShellArg entries} out=${lib.escapeShellArg out}
        # GRUB starts the first entry, whatever the submenus of former systems hold.
        first=$(grep -m 1 -oE '(^|[[:space:]])init=[^[:space:]]+' "$entries") || {
          echo "$entries has no boot entry with an init= parameter" >&2
          exit 1
        }
        system=''${first#*init=}
        system=''${system%/init}
        # Another form of the entry would never equal a running system, and
        # whoever waits for that would wait for ever.
        if [[ $system != ${lib.escapeShellArg store}/* ]] || [ ! -e "$system/nixos-version" ]; then
          echo "$entries starts $system, which is no NixOS system" >&2
          exit 1
        fi
        sync -f "$entries"
        printf '%s\n' "$system" >"$out.new"
        mv -f -- "$out.new" "$out"
      '';
    };
in
{
  flake.lib.startUpSystem = { inherit reader; };

  flake.modules.nixos.start-up-system =
    { config, pkgs, ... }:
    let
      cfg = config.vanixiets.startUpSystem;
      grub = config.boot.loader.grub;
    in
    {
      # A module that several others import.
      key = "vanixiets/start-up-system";

      options.vanixiets.startUpSystem = {
        enable = lib.mkEnableOption "the file that names the system this host starts from";
        directory = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = directory;
          description = "The directory with the file `path`, which holds the store path of the system that a restart brings. The file appears once that is certain, and a new file replaces it.";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = grub.enable && toString grub.default == "0" && !grub.extraEntriesBeforeNixOS;
            message = "vanixiets.startUpSystem: it takes GRUB's first entry for the one that starts, so it needs `boot.loader.grub` with `default = 0` and without `extraEntriesBeforeNixOS`.";
          }
        ];
        systemd.services.start-up-system = {
          description = "Write down which system this host starts from";
          wantedBy = [ "multi-user.target" ];
          unitConfig.RequiresMountsFor = "/boot";
          serviceConfig = {
            Type = "oneshot";
            TimeoutStartSec = 60;
            ExecStart = lib.getExe (reader pkgs { });
            RuntimeDirectory = baseNameOf directory;
            RuntimeDirectoryPreserve = true;
            UMask = "0022";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            PrivateNetwork = true;
          };
        };
        systemd.paths.start-up-system = {
          description = "The boot loader's file was replaced";
          wantedBy = [ "paths.target" ];
          pathConfig.PathChanged = "/boot/grub/grub.cfg";
        };
        # A replacement while the service runs may go unnoticed.
        systemd.timers.start-up-system = {
          description = "Every minute: which system this host starts from";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnActiveSec = "1min";
            OnUnitActiveSec = "1min";
            AccuracySec = "5s";
          };
        };
      };
    };
}
