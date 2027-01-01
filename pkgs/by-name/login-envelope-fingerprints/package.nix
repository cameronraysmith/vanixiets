# login-envelope-fingerprints: reads a JSON list of { host; account; line; }
# authorized_keys lines and prints one SQL VALUES row per key,
# ('<host>', '<account>', '<type>', 'SHA256:…', <command>, <from>), joined by
# ",\n"; a line ssh-keygen cannot read fails it. `rowsOf entries` is that
# output for flake.lib.loginEnvelope or fixtures; checks.x86_64-linux.login-envelope
# runs both.
{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  runCommand,
  writeText,
  openssh,
}:
let
  unwrapped = writers.writePython3Bin "login-envelope-fingerprints" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./login_envelope_fingerprints.py);
  package = symlinkJoin {
    name = "login-envelope-fingerprints";
    paths = [ unwrapped ];
    nativeBuildInputs = [ makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/login-envelope-fingerprints \
        --set PATH ${lib.makeBinPath [ openssh ]}
    '';
    passthru.rowsOf =
      entries:
      runCommand "login-envelope-rows" { } ''
        ${lib.getExe package} ${writeText "login-envelope.json" (builtins.toJSON entries)} > $out
      '';
    meta = {
      description = "Fingerprint authorized_keys lines into SQL VALUES rows of host, account, key type and fingerprint";
      license = lib.licenses.asl20;
      mainProgram = "login-envelope-fingerprints";
    };
  };
in
package
