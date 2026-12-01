{
  flake.modules.homeManager.mac-defaults =
    { lib, ... }:
    {
      targets.darwin.defaults = {
        "com.apple.LaunchServices".LSQuarantine = lib.mkDefault true;
        "com.apple.spaces".spans-displays = lib.mkDefault false;
        "com.apple.ActivityMonitor".UpdatePeriod = lib.mkDefault 1;
        "com.apple.menuextra.clock" = lib.mapAttrs (_: lib.mkDefault) {
          DateFormat = "EEE d MMM HH:mm:ss";
          FlashDateSeparators = false;
        };
      };
    };
}
