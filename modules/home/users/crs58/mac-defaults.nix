{
  # The Moonlander Mark I (VendorID 12951, ProductID 6505), pairs in the order
  # macOS stores them: TN2450 keyboard-page usages, 0x700000000 + usage.
  flake.users.crs58.macDefaults.keyboardModifierMappings."12951-6505-0" = [
    # Left Control acts as Left Command
    {
      Src = 30064771296;
      Dst = 30064771299;
    }
    # Left Command acts as Left Control
    {
      Src = 30064771299;
      Dst = 30064771296;
    }
    # Right Command acts as Right Control
    {
      Src = 30064771303;
      Dst = 30064771300;
    }
    # Caps Lock acts as Escape
    {
      Src = 30064771129;
      Dst = 30064771113;
    }
    # Right Control acts as Right Command
    {
      Src = 30064771300;
      Dst = 30064771303;
    }
  ];
  flake.users.crs58.macDefaults.raycastIgnore = true;
  flake.users.crs58.macDefaults.dockApps = [
    "neohtop"
    "wezterm"
    "fork"
    "jayjay"
    "zed"
    "helium"
    "zen"
    "linear"
    "raindrop"
    "skim"
    "livepdfviewer"
    "calibre"
    "zotero"
    "cyberduck"
    "agentsview"
    "claude"
    "tableplus"
    "obsidian"
    "bitwarden"
    "orbstack"
    "obs"
    "element"
    "discord"
    "zoom"
    "whatsapp"
    "slack"
    "system-settings"
  ];
}
