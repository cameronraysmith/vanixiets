# Sibling-file auto-merge into the pyrite host module, as containers.nix does.
{ ... }:
{
  flake.modules.nixos."machines/nixos/pyrite" =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # When the home router's hostapd restarts it sends no deauthentication, and the
      # BCM4350's firmware (brcmfmac 7.35.180.133, the only one there is) does not
      # report the beacon loss. wpa_supplicant therefore stays "connected" to a BSSID
      # that no longer has pyrite associated, for hours, until the link is reset. This
      # probes the gateway every minute and resets the link after three unanswered
      # probes. It runs as root: nmcli's device and radio changes need
      # NetworkManager's polkit network-control authorization, which a system account
      # without a login session does not hold, and arping needs CAP_NET_RAW.
      systemd.services.wifi-link-watchdog = {
        restartIfChanged = false;
        description = "Reconnect the Wi-Fi when its gateway stops answering";
        after = [ "NetworkManager.service" ];
        path = [
          pkgs.iproute2
          pkgs.iputils
          config.networking.networkmanager.package
        ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe pkgs.wifi-link-watchdog} wlp2s0";
          RuntimeDirectory = "wifi-link-watchdog";
          # The consecutive-failure count lives here between runs; a oneshot's
          # runtime directory is otherwise removed each time the run ends.
          RuntimeDirectoryPreserve = true;
        };
      };
      systemd.timers.wifi-link-watchdog = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnActiveSec = 60;
          OnUnitActiveSec = 60;
          AccuracySec = "5s";
        };
      };
    };
}
