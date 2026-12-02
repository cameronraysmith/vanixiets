# Raycast's state on a test account (flake.testAccountAppResets,
# lib/test-account-app-resets.nix). Its seeded preferences live in
# com.raycast.macos, which the reset deletes; the account's next home
# activation writes them again. Symbolic hotkey 64 is Spotlight's shortcut,
# which Raycast's first launch offers to turn off.
{
  flake.testAccountAppResets.raycast = {
    bundleIds = [ "com.raycast.macos" ];
    appPaths = [ "/Applications/Raycast.app" ];
    domains = [ "com.raycast.macos" ];
    paths = [
      "Library/Application Support/com.raycast.macos"
      "Library/Caches/com.raycast.macos"
      "Library/HTTPStorages/com.raycast.macos"
      "Library/HTTPStorages/com.raycast.macos.binarycookies"
      "Library/WebKit/com.raycast.macos"
      "Library/Saved Application State/com.raycast.macos.savedState"
      ".config/raycast"
    ];
    keychainServices = [ "com.raycast.macos" ];
    symbolicHotKeys = [ 64 ];
  };
}
