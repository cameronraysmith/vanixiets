# checks.x86_64-linux.root-key-stub: the judge of flake.lib.rootKeyStubProblems
# (modules/home/security/root-key.nix) accepts each committed stub with its
# attachment's rootKey.serial, and gives each mutant exactly its own message.
# The mutants are the two stubs swapped, a wrong serial, a second identity
# line, a private key line, and one changed character. Hosts that render a
# stub judge it again as a home assertion in their machine checks. The fixtures
# are files and literals, so the check runs on x86_64-linux only.
{ config, lib, ... }:
let
  inherit (config) flake;
in
{
  perSystem =
    { pkgs, system, ... }:
    let
      judge = flake.lib.rootKeyStubProblems;
      serials = lib.concatMap (
        h: lib.concatMap (a: lib.optional (a.rootKey != null) a.rootKey.serial) (lib.attrValues h.users)
      ) (lib.attrValues flake.fleet.hosts);
      stub = serial: builtins.readFile (../home/security/root-key + "/${toString serial}.txt");
      identityLine =
        text: lib.findFirst (lib.hasPrefix "AGE-PLUGIN-YUBIKEY-1") "" (lib.splitString "\n" text);
      a = lib.elemAt serials 0;
      b = lib.elemAt serials 1;
      # The last data character before the checksum, moved one place in the
      # bech32 alphabet; the checksum then fails.
      corrupted =
        let
          line = identityLine (stub a);
          i = lib.stringLength line - 7;
          c = lib.substring i 1 line;
        in
        lib.replaceStrings
          [ line ]
          [
            (lib.substring 0 i line + (if c == "Q" then "P" else "Q") + lib.substring (i + 1) 7 line)
          ]
          (stub a);
      accepted = lib.listToAttrs (
        map (s: {
          name = "committed-${toString s}";
          value = {
            text = stub s;
            serial = s;
            problems = 0;
          };
        }) serials
      );
      mutants = {
        swapped = {
          text = stub b;
          serial = a;
          message = "its stub is for the YubiKey with serial ${toString b}, not rootKey.serial ${toString a}";
        };
        wrongSerial = {
          text = stub a;
          serial = a + 1;
          message = "its stub is for the YubiKey with serial ${toString a}, not rootKey.serial ${toString (a + 1)}";
        };
        secondIdentity = {
          text = stub a + identityLine (stub b) + "\n";
          serial = a;
          message = "holds 2 AGE-PLUGIN-YUBIKEY-1 lines; a root identity file holds exactly one";
        };
        privateKey = {
          text = stub a + "AGE-SECRET-KEY-1QQQQ\n";
          serial = a;
          message = "holds an AGE-SECRET-KEY- line, a private key";
        };
        changedCharacter = {
          text = corrupted;
          serial = a;
          message = "its AGE-PLUGIN-YUBIKEY-1 line is not a valid stub (a character outside bech32, a failed checksum, or too short)";
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        root-key-stub = {
          class = "medium";
          measured = false;
        };
      };
      checks.root-key-stub = flake.lib.mkJudgeCheck pkgs {
        name = "root-key-stub";
        judge = case: judge { inherit (case) text serial; };
        cases = accepted // lib.mapAttrs (_: m: m // { problems = 1; }) mutants;
        assertions = [
          {
            assertion = lib.length serials == 2;
            message = "the fixtures pair two attachments with a rootKey, found ${toString (lib.length serials)}";
          }
        ]
        ++ lib.mapAttrsToList (name: m: {
          assertion = judge { inherit (m) text serial; } == [ m.message ];
          message = "${name}: expected only \"${m.message}\", the judge gave ${
            builtins.toJSON (judge {
              inherit (m) text serial;
            })
          }";
        }) mutants;
      };
    };
}
