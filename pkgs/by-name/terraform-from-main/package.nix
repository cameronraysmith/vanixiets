# terraform-from-main: OpenTofu on what main holds (terraform-from-main.sh).
# packages.terraform (modules/terranix/config.nix) is this package with the
# wrapped tofu and the rendered configuration; the default build has neither and
# refuses to run.
{
  lib,
  writeShellApplication,
  runCommand,
  coreutils,
  diffutils,
  flock,
  git,
  jq,
  openssh,
  tofu ? null,
  configuration ? null,
}:
let
  build =
    {
      tofu,
      configuration,
      program ? builtins.readFile ./terraform-from-main.sh,
    }:
    writeShellApplication {
      name = "terraform-from-main";
      runtimeInputs = lib.optional (tofu != null) tofu ++ [
        coreutils
        diffutils
        flock
        git
        jq
        openssh
      ];
      text = ''
        configuration=${lib.escapeShellArg (toString configuration)}
        ${program}
      '';
      meta = {
        description = "Plan and apply the cloud resources with the configuration and the state that main holds";
        license = lib.licenses.asl20;
        mainProgram = "terraform-from-main";
      };
    };

  # Stands in for OpenTofu: each apply raises the state's serial.
  standin = writeShellApplication {
    name = "tofu";
    runtimeInputs = [ jq ];
    text = builtins.readFile ./test-tofu.sh;
  };

  tested =
    program:
    build {
      tofu = standin;
      configuration = builtins.toFile "config.tf.json" "{}";
      inherit program;
    };
  source = builtins.readFile ./terraform-from-main.sh;
  # The program without the lines that call one of its guards; the test has to
  # notice each.
  without =
    guard:
    tested (
      lib.concatStringsSep "\n" (lib.filter (line: lib.trim line != guard) (lib.splitString "\n" source))
    );
in
(build { inherit tofu configuration; }).overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    tests.integration =
      runCommand "terraform-from-main-integration"
        {
          nativeBuildInputs = [
            git
            jq
            openssh
          ];
          PROGRAM = lib.getExe (tested source);
          WITHOUT_LANDED = lib.getExe (without "landed");
          WITHOUT_NEWEST = lib.getExe (without "newest \"$@\"");
          WITHOUT_KEEP = lib.getExe (without "keep");
          WITHOUT_RECOVER = lib.getExe (without "recover");
        }
        ''
          bash ${./test-terraform-from-main.sh}
          touch "$out"
        '';
  };
})
