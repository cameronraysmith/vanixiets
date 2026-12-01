# Per-keyboard modifier remaps live only in the current-host store, so these
# keys are the aggregate's one write to targets.darwin.currentHostDefaults.
# Change a mapping in the person's record, not in System Settings: the next
# activation overwrites the stored value with the record's. macOS applies the
# stored pairs to the device when the account next logs in, and switches them
# with the console user.
{
  flake.modules.homeManager.mac-defaults =
    {
      config,
      lib,
      flake,
      ...
    }:
    let
      own = flake.users.${flake.lib.accountOf config.home.username}.macDefaults.keyboardModifierMappings;
    in
    {
      targets.darwin.currentHostDefaults.NSGlobalDomain = lib.mapAttrs' (
        device: pairs:
        lib.nameValuePair "com.apple.keyboard.modifiermapping.${device}" (
          lib.mkOverride 900 (
            map (p: {
              HIDKeyboardModifierMappingSrc = p.Src;
              HIDKeyboardModifierMappingDst = p.Dst;
            }) pairs
          )
        )
      ) own;
    };
}
