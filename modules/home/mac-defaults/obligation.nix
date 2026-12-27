# The judge every darwin machine check asserts. It requires that:
# - no per-account preference is left to nix-darwin, which writes it for the
#   admin account only;
# - every attached home imports mac-defaults;
# - every current-host key a home writes is a keyboard modifier mapping of
#   NSGlobalDomain;
# - every application tile of each home's Dock is a table application that its
#   Mac installs, so no Dock shows a placeholder for a missing application.
{ config, lib, ... }:
let
  inherit (config.flake.lib) macApplications;
  byPath = lib.mapAttrs' (name: app: lib.nameValuePair app.path name) macApplications;

  # The application path of a Dock tile, from home-manager's shorthand
  # (`_CFURLString` a plain path) or a raw file:// tile; null for a tile that
  # is no application, such as a spacer or a folder.
  appPath =
    tile:
    let
      url = tile.tile-data.file-data._CFURLString or null;
      path = lib.removeSuffix "/" (
        builtins.replaceStrings [ "%20" ] [ " " ] (lib.removePrefix "file://" url)
      );
    in
    if url != null && lib.hasSuffix ".app" path then path else null;

  # Whether a Mac installs an application's provider: macOS's own, a cask it
  # installs, or a Mac App Store app it installs.
  installedOn =
    hostConfig: provider:
    provider ? system
    || (provider ? cask && lib.elem provider.cask (map (c: c.name) hostConfig.homebrew.casks))
    || (provider ? mas && lib.elem provider.mas (lib.attrNames hostConfig.homebrew.masApps));

  failures =
    name: hostConfig:
    let
      homes = hostConfig.home-manager.users;
      installed = installedOn hostConfig;
      describe =
        provider: if provider ? cask then "cask ${provider.cask}" else "Mac App Store app ${provider.mas}";

      perAccount =
        account:
        let
          home = homes.${account} or null;
          marked = home != null && (home.vanixiets.macDefaults or false);
          tiles =
            if marked then home.targets.darwin.defaults."com.apple.dock".persistent-apps or null else null;
          paths = lib.filter (p: p != null) (map appPath (if tiles == null then [ ] else tiles));
          currentHost = if marked then home.targets.darwin.currentHostDefaults else { };
          currentHostKeys = lib.concatMap (
            domain:
            map (key: { inherit domain key; }) (
              lib.attrNames (lib.filterAttrs (_: v: v != null) currentHost.${domain})
            )
          ) (lib.attrNames currentHost);
          outsideException =
            k:
            k.domain != "NSGlobalDomain"
            || builtins.match "com\\.apple\\.keyboard\\.modifiermapping\\..*" k.key == null;
        in
        if !marked then
          [
            "${name}: ${account}'s home does not import mac-defaults (no vanixiets.macDefaults); every attached home on a Mac takes flake.darwinHomeParts"
          ]
        else
          map (
            k:
            "${name}: ${account}'s home writes current-host key ${k.domain} ${k.key}; only NSGlobalDomain's com.apple.keyboard.modifiermapping.* keys belong in the current-host store"
          ) (lib.filter outsideException currentHostKeys)
          ++ lib.concatMap (
            path:
            if !(byPath ? ${path}) then
              [ "${name}: ${account}'s Dock names ${path}, which is not in flake.lib.macApplications" ]
            else
              let
                app = byPath.${path};
                provider = macApplications.${app}.provider;
              in
              lib.optional (
                !installed provider
              ) "${name}: ${account}'s Dock names ${app}, whose ${describe provider} this Mac does not install"
          ) paths;
      # requiresPrimaryUser omits some per-account options nix-darwin writes
      # (iCal), so a non-empty per-account activation text fails as well.
      perAccountOptions = lib.filter (lib.hasPrefix "system.defaults.") hostConfig.system.requiresPrimaryUser;
      perAccountWrites = hostConfig.system.activationScripts.userDefaults.text or "";
    in
    (
      if perAccountOptions != [ ] then
        map (
          option:
          "${name}: ${option} is set; nix-darwin writes it for the admin account only, so it belongs in home/mac-defaults"
        ) perAccountOptions
      else
        lib.optional (perAccountWrites != "")
          "${name}: system.activationScripts.userDefaults writes per-account preferences; nix-darwin writes them for the admin account only, so they belong in home/mac-defaults"
    )
    ++ lib.concatMap perAccount (lib.attrNames hostConfig.home-manager-integration.attachments);
in
{
  flake.lib.perUserMacDefaultsObligations = {
    inherit failures installedOn;
  };

  fleetObligations.perUserMacDefaults = {
    classes = [ "darwin" ];
    inherit failures;
  };
}
