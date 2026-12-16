# A kernel panic reboots the host ten seconds later instead of halting it
# until the hardware watchdog, if any, resets it. A host may set its own
# delay.
{
  flake.modules.nixos.base-panic-reboot =
    { lib, ... }:
    {
      boot.kernel.sysctl."kernel.panic" = lib.mkDefault 10;
    };
}
