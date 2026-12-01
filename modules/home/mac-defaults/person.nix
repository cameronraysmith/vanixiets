# The person's layer over the baseline, at mkOverride 900: above the baseline
# (mkDefault), below an attachment's overrides, so lists replace rather than
# concatenate. preferences is evaluated in home-manager's targets.darwin.defaults
# option space (declared options type-checked, other keys freeform), keeping
# every freeform key and each declared option defined above its default. A
# Dock list set through preferences replaces the dockApps list.
{ inputs, ... }:
{
  flake.modules.homeManager.mac-defaults =
    {
      config,
      lib,
      flake,
      ...
    }:
    let
      account = flake.lib.accountOf config.home.username;
      own = flake.users.${account}.macDefaults;
      space = lib.evalModules {
        modules = [
          "${inputs.home-manager}/modules/targets/darwin/user-defaults/opts-allhosts.nix"
          own.preferences
        ];
      };
      defined =
        domain: key:
        let
          opt = space.options.${domain}.${key} or null;
        in
        !(lib.isOption opt) || opt.highestPrio < (lib.mkOptionDefault null).priority;
      kept = lib.filterAttrs (_: keys: keys != { }) (
        lib.mapAttrs (domain: lib.filterAttrs (key: _: defined domain key)) (
          removeAttrs space.config [ "_module" ]
        )
      );
      dockTiles = map (n: flake.lib.macApplications.${n}.path) (flake.lib.dockAppsOf account);
      personal = kept // {
        "com.apple.dock" = {
          persistent-apps = dockTiles;
        }
        // kept."com.apple.dock" or { };
      };
    in
    {
      options.vanixiets.macDefaults = lib.mkOption {
        type = lib.types.bool;
        default = true;
        readOnly = true;
        internal = true;
        description = "Marks a home that imports mac-defaults; the perUserMacDefaults obligation reads it.";
      };

      config.targets.darwin.defaults = lib.mapAttrs (_: lib.mapAttrs (_: lib.mkOverride 900)) personal;
    };
}
