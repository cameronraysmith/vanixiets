{
  lib,
  writeShellApplication,
  runCommand,
  git,
  gitleaks,
  jq,
  flock,
  coreutils,
  gnugrep,
}:
let
  carlyMemorySync = writeShellApplication {
    name = "carly-memory-sync";
    runtimeInputs = [
      git
      gitleaks
      jq
      flock
      coreutils
    ];
    text = builtins.readFile ./carly-memory-sync.sh;
    meta = {
      description = "Commit carly/ (Carly's memory) and logs/todo/ in a local clone after a gitleaks scan, without contacting a remote";
      license = lib.licenses.mit;
      mainProgram = "carly-memory-sync";
    };
  };

  testCarlyMemorySync = writeShellApplication {
    name = "test-carly-memory-sync";
    runtimeInputs = [
      git
      flock
      coreutils
      gnugrep
      carlyMemorySync
    ];
    text = builtins.readFile ./test-carly-memory-sync.sh;
  };

  integrationTest =
    runCommand "carly-memory-sync-integration"
      {
        nativeBuildInputs = [ testCarlyMemorySync ];
      }
      ''
        test-carly-memory-sync
        touch "$out"
      '';
in
carlyMemorySync.overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    tests = (old.passthru.tests or { }) // {
      integration = integrationTest;
    };
  };
})
