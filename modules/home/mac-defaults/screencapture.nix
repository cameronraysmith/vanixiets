{
  flake.modules.homeManager.mac-defaults =
    { lib, ... }:
    {
      targets.darwin.defaults."com.apple.screencapture" = lib.mapAttrs (_: lib.mkDefault) {
        disable-shadow = true;
        location = "~/Downloads";
        show-thumbnail = true;
        type = "png";
        target = "file";
      };
    };
}
