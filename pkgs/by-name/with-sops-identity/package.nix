# with-root-key and with-operator-key: run one command with one sops identity
# selected, and refuse deploys (with-sops-identity.sh says what each sets).
# identityFile is the root identity file; the root-key home module passes its
# vanixiets.rootKey.identityFile, and the default build names none, so its
# with-root-key refuses to run.
{
  lib,
  writeShellApplication,
  runCommand,
  buildGoModule,
  age,
  sops,
  ssh-to-age,
  openssh,
  coreutils,
  gnugrep,
  gnused,
  bash,
  callPackage,
  identityFile ? null,
}:
let
  runtimeInputs = [
    coreutils
    ssh-to-age
    openssh
  ];

  script = writeShellApplication {
    name = "with-sops-identity";
    inherit runtimeInputs;
    # caller_path is the caller's PATH without the runtime inputs the line
    # above it prepends, so the command runs with the caller's own programs.
    text = ''
      caller_path=''${PATH#"${lib.makeBinPath runtimeInputs}:"}
      root_identity_file=${lib.escapeShellArg (if identityFile == null then "" else identityFile)}
      ${builtins.readFile ./with-sops-identity.sh}
    '';
  };

  standinPlugin = buildGoModule {
    pname = "age-plugin-yubikey-standin";
    inherit (age) version src vendorHash;
    postPatch = ''
      mkdir -p cmd/age-plugin-yubikey
      cp ${./test-plugin.go} cmd/age-plugin-yubikey/main.go
    '';
    subPackages = [ "cmd/age-plugin-yubikey" ];
    doCheck = false;
  };

  test = writeShellApplication {
    name = "test-with-sops-identity";
    runtimeInputs = [
      bash
      coreutils
      gnugrep
      gnused
      age
      sops
      ssh-to-age
      openssh
      standinPlugin
    ];
    text = builtins.readFile ./test-with-sops-identity.sh;
    # The test passes literal shell text to bash -c and to its mutations, and
    # its checks are `test && grep || report` lines.
    excludeShellChecks = [
      "SC2015"
      "SC2016"
    ];
  };

  package =
    runCommand "with-sops-identity"
      {
        passthru.tests.integration =
          runCommand "with-sops-identity-integration"
            {
              nativeBuildInputs = [ test ];
              SOURCE = ./with-sops-identity.sh;
              BUILT = package;
              BUILT_MISSING = callPackage ./package.nix { identityFile = "/nonexistent/root.txt"; };
            }
            ''
              test-with-sops-identity
              touch "$out"
            '';
        meta = {
          description = "Run one command with the root or the operator sops identity selected, refusing deploys";
          license = lib.licenses.mit;
          mainProgram = "with-root-key";
        };
      }
      ''
        mkdir -p "$out/bin"
        ln -s ${lib.getExe script} "$out/bin/with-root-key"
        ln -s ${lib.getExe script} "$out/bin/with-operator-key"
      '';
in
package
