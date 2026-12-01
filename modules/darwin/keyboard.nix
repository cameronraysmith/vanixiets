# Caps Lock types Escape on every keyboard, for every account. nix-darwin
# applies the mapping with `hidutil`, as root, at each activation and again at
# boot from its activate-system daemon; it writes no account's preferences.
# A keyboard with no Caps Lock key, such as a Moonlander running the
# crs-moonlander layout, is unaffected.
{
  flake.modules.darwin.base-keyboard = {
    system.keyboard = {
      enableKeyMapping = true;
      remapCapsLockToEscape = true;
    };
  };
}
