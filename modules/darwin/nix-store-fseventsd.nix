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
        default = true;
        description = ''
          Whether fseventsd ignores the Nix store volume; on by default, so
          every Mac takes it from the darwin base. When true and /nix is the
          root of its own volume, activation makes /nix/.fseventsd/ignore and
          removes /nix/.fseventsd/no_log, which fseventsd checks first and
          which leaves events delivered. fseventsd then delivers no event on
          the volume, so Finder stops resynchronising /nix/store on every
          store change. The cost: no FSEvents watcher (Finder, editors,
          fswatch or watchexec on their FSEvents backend) sees changes under
          /nix; kqueue and polling watchers are unaffected. fseventsd reads the
          marker when the volume is mounted, so a change takes effect at the
          Mac's next restart. To turn it off on one host, set this to false in
          that host's file, activate and restart: activation then removes the
          marker if it is there and otherwise writes nothing; removing this
          module alone leaves the marker in place.
          `nix-store-fseventsd status` reports whether the marker is in
          effect, and `nix-store-fseventsd status --probe` whether an FSEvents
          event still reaches a watcher. The marker is undocumented by Apple,
          so run the probe after a macOS update.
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
