# The applications a Dock list may name, each with its path and the one
# provider that puts it on a Mac: a Homebrew cask, a Mac App Store entry of
# homebrew.masApps, or macOS itself. A person's list is
# flake.users.<account>.macDefaults.dockApps (home/mac-defaults/
# person-options.nix); dockAppsOf is the one reading of it, used by the home
# aspect for the tiles and by base-mac-dock-apps for the casks.
{ config, ... }:
let
  cask = name: path: {
    inherit path;
    provider.cask = name;
  };
  mas = name: path: {
    inherit path;
    provider.mas = name;
  };
in
{
  flake.lib.macApplications = {
    neohtop = cask "neohtop" "/Applications/NeoHtop.app";
    wezterm = cask "wezterm@nightly" "/Applications/WezTerm.app";
    fork = cask "fork" "/Applications/Fork.app";
    jayjay = cask "hewigovens/tap/jayjay" "/Applications/JayJay.app";
    zed = cask "zed" "/Applications/Zed.app";
    helium = cask "helium-browser" "/Applications/Helium.app";
    zen = cask "zen" "/Applications/Zen.app";
    google-chrome = cask "google-chrome" "/Applications/Google Chrome.app";
    linear = cask "linear" "/Applications/Linear.app";
    raindrop = cask "raindropio" "/Applications/Raindrop.io.app";
    skim = cask "skim" "/Applications/Skim.app";
    livepdfviewer = mas "livepdfviewer" "/Applications/LivePDFviewer.app";
    calibre = cask "calibre" "/Applications/calibre.app";
    zotero = cask "zotero" "/Applications/Zotero.app";
    cyberduck = cask "cyberduck" "/Applications/Cyberduck.app";
    agentsview = cask "agentsview" "/Applications/AgentsView.app";
    claude = cask "claude" "/Applications/Claude.app";
    tableplus = cask "tableplus" "/Applications/TablePlus.app";
    obsidian = cask "obsidian" "/Applications/Obsidian.app";
    bitwarden = mas "bitwarden" "/Applications/Bitwarden.app";
    orbstack = cask "orbstack" "/Applications/OrbStack.app";
    obs = cask "obs" "/Applications/OBS.app";
    element = cask "element" "/Applications/Element.app";
    discord = cask "discord" "/Applications/Discord.app";
    zoom = cask "zoom" "/Applications/zoom.us.app";
    whatsapp = mas "whatsapp" "/Applications/WhatsApp.app";
    slack = cask "slack" "/Applications/Slack.app";
    system-settings = {
      path = "/System/Applications/System Settings.app";
      provider.system = true;
    };
  };

  # Everyday applications for a person who names no list of their own: no
  # developer or administration tools.
  flake.lib.macDockDefaultApps = [
    "helium"
    "zen"
    "google-chrome"
    "linear"
    "raindrop"
    "skim"
    "livepdfviewer"
    "calibre"
    "zotero"
    "claude"
    "obsidian"
    "bitwarden"
    "obs"
    "element"
    "discord"
    "zoom"
    "whatsapp"
    "slack"
    "system-settings"
  ];

  flake.lib.dockAppsOf =
    account:
    let
      own = config.flake.users.${account}.macDefaults.dockApps;
    in
    if own == null then config.flake.lib.macDockDefaultApps else own;
}
