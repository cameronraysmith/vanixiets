# checks.x86_64-linux.mesh-crypto: each member's key exchange follows its
# registry record.
# - The judge of flake.lib.meshHostFilesObligations
#   (clan/inventory/services/tincr.nix) finds a missing, a stray and a
#   differing rendered host file, each with its own message.
# - flake.lib.meshHostFileOf writes SPTPSCipher and SPTPSKex for a synthetic
#   "pq" record and neither for a synthetic "default" one (the cases classical
#   and hybrid).
# - flake.lib.meshHostFiles carries SPTPSCipher and SPTPSKex for cinnabar and
#   never for a phone.
# - flake.lib.meshCryptoProblem refuses "pq" on a phone only.
#
# The obligation itself runs on every checks.<system>.nixos-<host> and
# darwin-<host> (machines.nix), comparing each peer's rendered
# services.tincr.networks.vanixiets.hosts with flake.lib.meshHostFiles. No
# host is evaluated here; the fixtures are literals.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      inherit (self.lib)
        meshHostFileOf
        meshHostFiles
        meshHostFilesObligations
        meshCryptoProblem
        ;
      expected = {
        a = "Subnet = fd00::a/128\n";
        b = "Subnet = fd00::b/128\n";
      };
      cases = {
        equal = {
          rendered = expected;
          problems = 0;
        };
        differs = {
          rendered = expected // {
            b = "Subnet = fd00::b/128\nSPTPSKex = x25519-mlkem768\n";
          };
          problems = 1;
        };
        missing = {
          rendered = removeAttrs expected [ "b" ];
          problems = 1;
        };
        stray = {
          rendered = expected // {
            c = "Subnet = fd00::c/128\n";
          };
          problems = 1;
        };
        classical = {
          judge = keyExchangeProblems;
          meshCrypto = "default";
          problems = 0;
        };
        hybrid = {
          judge = keyExchangeProblems;
          meshCrypto = "pq";
          problems = 0;
        };
      };
      judge =
        case:
        meshHostFilesObligations.mismatches {
          inherit (case) rendered;
          inherit expected;
        };
      record = meshCrypto: {
        address = "fd00::1";
        endpoints = [ ];
        publicKey = "key";
        inherit meshCrypto;
      };
      kexLines = [
        "SPTPSCipher = aes-256-gcm"
        "SPTPSKex = x25519-mlkem768"
      ];
      # The lines a synthetic record's host file carries that its setting
      # forbids, or lacks that its setting requires.
      keyExchangeProblems =
        case:
        let
          lines = lib.splitString "\n" (meshHostFileOf (record case.meshCrypto));
        in
        if case.meshCrypto == "pq" then
          map (l: "a \"pq\" record's host file lacks ${l}") (lib.subtractLists lines kexLines)
        else
          map (l: "a \"default\" record's host file carries ${l}") (
            lib.filter (l: lib.hasPrefix "SPTPSCipher" l || lib.hasPrefix "SPTPSKex" l) lines
          );
      hasPq = file: lib.all (l: lib.hasInfix l file) kexLines;
      hasEither = file: lib.hasInfix "SPTPSCipher" file || lib.hasInfix "SPTPSKex" file;
      phoneMessage = "flake.fleet.hosts.pixel11.meshCrypto: a phone's host file never carries the key-exchange lines, so a phone keeps \"default\"";
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.mesh-crypto.class = "small";
      checks.mesh-crypto = self.lib.mkJudgeCheck pkgs {
        name = "mesh-crypto";
        inherit judge cases;
        assertions = [
          {
            assertion = judge cases.differs == [ "b: rendered host file differs from flake.lib.meshHostFiles" ];
            message = "differs gives ${builtins.toJSON (judge cases.differs)}";
          }
          {
            assertion = judge cases.missing == [ "b: in flake.lib.meshHostFiles but not rendered" ];
            message = "missing gives ${builtins.toJSON (judge cases.missing)}";
          }
          {
            assertion = judge cases.stray == [ "c: rendered but not in flake.lib.meshHostFiles" ];
            message = "stray gives ${builtins.toJSON (judge cases.stray)}";
          }
          {
            assertion = hasPq meshHostFiles.cinnabar;
            message = "meshHostFiles.cinnabar lacks SPTPSCipher or SPTPSKex";
          }
          {
            assertion = !hasEither meshHostFiles.pixel11;
            message = "meshHostFiles.pixel11, a phone's host file, carries a key-exchange line";
          }
          {
            assertion = meshCryptoProblem "pixel11" "android" "pq" == phoneMessage;
            message = "meshCryptoProblem on a phone set to \"pq\" gives ${
              builtins.toJSON (meshCryptoProblem "pixel11" "android" "pq")
            }";
          }
          {
            assertion =
              meshCryptoProblem "pixel11" "android" "default" == null
              && meshCryptoProblem "cinnabar" "nixos" "pq" == null
              && meshCryptoProblem "stibnite" "darwin" "pq" == null;
            message = "meshCryptoProblem refuses a phone at \"default\" or a NixOS or darwin host at \"pq\"";
          }
        ];
      };
    };
}
