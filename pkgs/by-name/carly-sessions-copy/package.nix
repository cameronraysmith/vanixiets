{
  lib,
  writers,
  python3Packages,
  runCommand,
  python3,
}:
let
  carlySessionsCopy = writers.writePython3Bin "carly-sessions-copy" {
    libraries = [ python3Packages.google-re2 ];
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./carly_sessions_copy.py);
in
carlySessionsCopy.overrideAttrs (old: {
  meta = {
    description = "Copy omp session files for searching, masked by the telemetry collector's credential rules";
    license = lib.licenses.asl20;
    mainProgram = "carly-sessions-copy";
  };
  passthru = (old.passthru or { }) // {
    # The program as a module, for agent-session-mask.
    module = ./carly_sessions_copy.py;
    tests.integration =
      runCommand "carly-sessions-copy-integration" { nativeBuildInputs = [ python3 ]; }
        ''
          python3 ${./test_carly_sessions_copy.py} ${lib.getExe carlySessionsCopy}
          touch "$out"
        '';
  };
})
