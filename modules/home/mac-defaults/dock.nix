# The Dock. Its application list is not set here: person.nix writes every
# person's list, flake.lib.dockAppsOf, which is the default list for a person
# without one. The Dock reads its preferences when it starts, so the account's
# own Dock is restarted after the import, and only when the imported plist
# differs from the one recorded at the last restart.
{
  flake.modules.homeManager.mac-defaults =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      dock = lib.filterAttrs (_: v: v != null) config.targets.darwin.defaults."com.apple.dock";
      # The file home-manager's setDarwinDefaults imports: same name, same text.
      dockPlist = pkgs.writeText "com.apple.dock.plist" (lib.generators.toPlist { escape = true; } dock);
    in
    {
      targets.darwin.defaults."com.apple.dock" = lib.mapAttrs (_: lib.mkDefault) {
        appswitcher-all-displays = true;
        autohide = true;
        autohide-delay = 0.0;
        autohide-time-modifier = 0.15;
        dashboard-in-overlay = false;
        enable-spring-load-actions-on-all-items = false;
        expose-animation-duration = 0.1;
        expose-group-apps = true;
        launchanim = true;
        mineffect = "scale";
        minimize-to-application = false;
        mouse-over-hilite-stack = true;
        mru-spaces = false;
        orientation = "bottom";
        show-process-indicators = true;
        show-recents = true;
        showhidden = true;
        static-only = false;
        tilesize = 48;
        # Hot corners (1 = disabled)
        wvous-bl-corner = 1;
        wvous-br-corner = 5;
        wvous-tl-corner = 1;
        wvous-tr-corner = 1;
      };

      home.activation.restartDockOnChange = lib.mkIf (dock != { }) (
        lib.hm.dag.entryAfter [ "setDarwinDefaults" ] ''
          dockPlist=${dockPlist}
          dockRecord="${config.xdg.stateHome}/vanixiets/dock-plist"
          if [[ "$(readlink "$dockRecord" 2>/dev/null)" != "$dockPlist" ]]; then
            verboseEcho "Restarting the Dock for its changed preferences"
            run /usr/bin/killall -q Dock || true
            run mkdir -p "$(dirname "$dockRecord")"
            run ln -sfn "$dockPlist" "$dockRecord"
          fi
        ''
      );
    };
}
