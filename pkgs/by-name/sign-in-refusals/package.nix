# It reads systemd's journal, so on other systems than Linux this file yields null.
{
  lib,
  stdenv,
  writeShellApplication,
  runCommandLocal,
  coreutils,
  gnugrep,
  gnused,
  systemd,
}:
let
  sign-in-refusals = writeShellApplication {
    name = "sign-in-refusals";
    runtimeInputs = [
      coreutils
      gnugrep
      gnused
      systemd
    ];
    text = builtins.readFile ./sign-in-refusals.sh;
    passthru = { inherit tests; };
    meta = {
      description = "Count the sign-ins that each sign-in server refused and let through in the last hour, as Prometheus metrics";
      license = lib.licenses.asl20;
      mainProgram = "sign-in-refusals";
      platforms = lib.platforms.linux;
    };
  };
  tests.counts = runCommandLocal "sign-in-refusals-counts" { } ''
    bash ${./test-sign-in-refusals.sh} ${./sign-in-refusals.sh}
    touch $out
  '';
in
if stdenv.hostPlatform.isLinux then sign-in-refusals else null
