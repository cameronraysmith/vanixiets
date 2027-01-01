# with-root-key and with-operator-key: run one command with one sops identity
# selected, and refuse deploys (with-sops-identity.sh says what each sets).
# identityFile is the root identity file; the root-key home module passes its
# vanixiets.rootKey.identityFile, and the default build names none, so its
# with-root-key refuses to run. updateHosts are the machines with-root-key
# --alone updates by hand.
{
  lib,
  stdenv,
  writeTextFile,
  writeShellApplication,
  runCommand,
  runtimeShell,
  shellcheck-minimal,
  buildGoModule,
  age,
  sops,
  ssh-to-age,
  openssh,
  coreutils,
  gnugrep,
  gnused,
  bash,
  python3,
  callPackage,
  identityFile ? null,
  updateHosts ? [
    "cinnabar"
    "magnetite"
    "pyrite"
    "argentum"
    "rosegold"
  ],
}:
let
  runtimeInputs = [
    coreutils
    ssh-to-age
    openssh
  ];

  # Not writeShellApplication, whose interpreter line takes no flags: -p
  # (privileged mode) keeps a caller's BASH_ENV and exported functions out
  # of the process that reads the passphrase. The script puts runtime_path
  # ahead of PATH itself, after re-executing under -p if run without it.
  script = writeTextFile {
    name = "with-sops-identity";
    executable = true;
    destination = "/bin/with-sops-identity";
    text = ''
      #!${runtimeShell} -p
      runtime_path=${lib.escapeShellArg (lib.makeBinPath runtimeInputs)}
      root_identity_file=${lib.escapeShellArg (if identityFile == null then "" else identityFile)}
      root_update_hosts=(${lib.escapeShellArgs updateHosts})
      ${builtins.readFile ./with-sops-identity.sh}
    '';
    checkPhase = ''
      ${stdenv.shellDryRun} "$target"
      ${lib.getExe shellcheck-minimal} "$target"
    '';
    meta.mainProgram = "with-sops-identity";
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
      python3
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
              TTY_DRIVER = ./tty-driver.py;
              BUILT = package;
              BUILT_MISSING = callPackage ./package.nix { identityFile = "/nonexistent/root.txt"; };
            }
            ''
              test-with-sops-identity
              touch "$out"
            '';
        meta = {
          description = "Run one command with the root or the operator sops identity selected, refusing deploys";
          license = lib.licenses.asl20;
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
