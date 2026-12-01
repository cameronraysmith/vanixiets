# Magic Mouse and trackpad, each written to its built-in and its Bluetooth
# domain.
{
  flake.modules.homeManager.mac-defaults =
    { lib, ... }:
    let
      mouse = lib.mapAttrs (_: lib.mkDefault) {
        MouseButtonMode = "OneButton";
      };
      trackpad = lib.mapAttrs (_: lib.mkDefault) {
        ActuationStrength = 1;
        Clicking = true;
        Dragging = true;
        FirstClickThreshold = 1;
        SecondClickThreshold = 2;
        TrackpadRightClick = true;
        TrackpadThreeFingerDrag = false;
        TrackpadThreeFingerTapGesture = 0;
      };
    in
    {
      targets.darwin.defaults = {
        "com.apple.AppleMultitouchMouse" = mouse;
        "com.apple.driver.AppleMultitouchMouse.mouse" = mouse;
        "com.apple.AppleMultitouchTrackpad" = trackpad;
        "com.apple.driver.AppleBluetoothMultitouch.trackpad" = trackpad;
      };
    };
}
