# Held back: MGLRU, the newer page reclaim of Linux, can loop without freeing
# memory when ZFS reads find only pages they may not swap out. That very likely
# froze magnetite. The older reclaim did not loop in any test, but it gets less
# done while memory is short.
# Next: drop this once the kernel has fe3135e5fab1, the main tree's own fix.
# Dropping it changes nothing until a restart. Writing `y` acts at once.
{
  flake.modules.nixos.mglru-off = {
    systemd.tmpfiles.rules = [ "w /sys/kernel/mm/lru_gen/enabled - - - - 0" ];
  };
}
