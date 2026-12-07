# Finder resynchronises a whole directory on each FSEvents event under a path
# it has once shown, so a symlink into /nix/store seen in Finder makes every
# store change cost it a listing of the entire store. fseventsd delivers no
# event on a volume whose root holds .fseventsd/ignore. The step never fails
# an activation: a missing marker leaves events delivered as before, which a
# failed activation would not improve.
{ config, ... }:
let
  inherit (config.flake.lib) activationOrder;
in
{
  flake.modules.darwin.base-nix-store-fseventsd =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.vanixiets.nixStoreFsevents;
      exe = lib.getExe pkgs.nix-store-fseventsd;
      action = if cfg.ignore then "ignore" else "deliver";
    in
    {
      options.vanixiets.nixStoreFsevents.ignore = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Whether fseventsd ignores the Nix store volume; off by default, so a
          host sets it. When true and /nix is the root of its own volume,
          activation makes /nix/.fseventsd/ignore and removes
          /nix/.fseventsd/no_log, which fseventsd checks first and which leaves
          events delivered. fseventsd then delivers no event on the volume, so
          Finder stops resynchronising /nix/store on every store change. The
          cost: no FSEvents watcher (Finder, editors, fswatch or watchexec on
          their FSEvents backend) sees changes under /nix; kqueue and polling
          watchers are unaffected. fseventsd reads the marker when the volume
          is mounted, so a change takes effect after the next restart. When
          false, activation removes the marker if it is there and otherwise
          writes nothing. To undo it, set this to false, activate and restart;
          removing this module alone leaves the marker in place.
          `nix-store-fseventsd status` reports whether the marker is in effect.
        '';
      };

      config = {
        environment.systemPackages = [ pkgs.nix-store-fseventsd ];

        system.activationScripts.postActivation.text = lib.mkOrder activationOrder.nixStoreFseventsd ''
          ${exe} ${action} /nix || echo "nix-store-fseventsd ${action} /nix failed with status $?; activation continues" >&2
        '';
      };
    };
}
