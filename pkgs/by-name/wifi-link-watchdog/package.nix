{
  lib,
  writeShellApplication,
  coreutils,
}:
writeShellApplication {
  name = "wifi-link-watchdog";
  # ip, arping and nmcli are the host's own and come from the unit's PATH, so the
  # package builds on every system and its check can put stubs in their place.
  runtimeInputs = [ coreutils ];
  text = builtins.readFile ./wifi-link-watchdog.sh;
  meta = {
    description = "Reconnect a Wi-Fi interface through NetworkManager when its gateway stops answering";
    license = lib.licenses.asl20;
    mainProgram = "wifi-link-watchdog";
  };
}
