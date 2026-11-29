# Fails on a justfile recipe that is not an entry point and has no exception
# pinned to its body hash, or on a stale exception (./justfile-entry-points/judge.py).
{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.justfile-entry-points = {
        class = "medium";
        measured = false;
      };
      checks.justfile-entry-points =
        let
          exceptions = lib.listToAttrs (
            map (entry: lib.nameValuePair entry.recipe entry.bodySha256) [
              {
                recipe = "bun::_hold-scan";
                bodySha256 = "baff797322a347f36b29cb688ca791e1662ab628fa70c0ee3166ec56569c7f62";
              }
              {
                recipe = "bun::_json-cmd";
                bodySha256 = "c5466dfd24f934beb7b8df254e3e1790b25855fe5ceefb7095a094e901d3ae86";
              }
              {
                recipe = "activate-darwin";
                bodySha256 = "72b81147393c9608a2efd9842f8fbf38657f8e3b622d7d384eb473348b99dab1";
              }
              {
                recipe = "activate";
                bodySha256 = "4e741bcd0b81c8e9093f417a195b554cf5fa04d7e08ac749867965b1cdfbcc80";
              }
              {
                recipe = "agents::skills-index";
                bodySha256 = "cf2e74100d96e2963e9326b7927c837a60aed336e1e99927e7327653cb181967";
              }
              {
                recipe = "bun::bump-all";
                bodySha256 = "fe3a9a6ef15d2e2e113e10438d47f0fe2f3ef4d21a319dbeb5d73d2aeef0509a";
              }
              {
                recipe = "bun::holds";
                bodySha256 = "49803b35bc0bfa9fcfdab954e03d52f70336f1e49032e01e4beb212b907c579c";
              }
              {
                recipe = "bun::repin-playwright";
                bodySha256 = "ca5053143b17382ba70e4560dd7d34810da35edd70909d7c019d058eb88a3cc1";
              }
              {
                recipe = "bun::update-latest-stable";
                bodySha256 = "5ba8f0c9824cf18a026bc308e7b646d5fff8be2e0188866225dd5cae1328565e";
              }
              {
                recipe = "check-fast";
                bodySha256 = "fc856f71c404a812be26fe11470ab59f35a1d5ed0e4e9fd2234970b3af38f49a";
              }
              {
                recipe = "check-ifd";
                bodySha256 = "09263310c100ec80972e9440988d514ea86d2d02b5a9a6593f3ac49359e9f8ad";
              }
              {
                recipe = "secrets::check";
                bodySha256 = "57097648b67c3331129ce5227de8fe50f4646e800a1f6375d16b03af044cc822";
              }
              {
                recipe = "check-uncached-machine";
                bodySha256 = "b4cff776d5e521e6f7de779a9b405cce7ea90fdc2405c1a1c576900b167b141d";
              }
              {
                recipe = "check-uncached";
                bodySha256 = "48eef5ac9e2236232827cbd100534b2340b698bc2982946933ba30bb73a53fb6";
              }
              {
                recipe = "check";
                bodySha256 = "8454d15e8530cac91ff63ace4b4f8e0e848b7c8ff3cbc01f49a4183b7a5e8b3d";
              }
              {
                recipe = "comment-gate";
                bodySha256 = "9c0ec6da281f5495a5668691f98eaf01f212a91fbd7d572010e93cc6e7734c41";
              }
              {
                recipe = "docs::diagrams-build";
                bodySha256 = "4047203b5cc97bb3ed9d8a334049ffd4c9e7185698659aca84ad8b1f8a4ac047";
              }
              {
                recipe = "docs::deploy-preview";
                bodySha256 = "722cc09ed4e1fa36cdf9a308d8de758f60d6d33d675b9f8e90547711a9ae733e";
              }
              {
                recipe = "docs::deploy-production";
                bodySha256 = "b3b9de1bb7c3d512cd4a362dcb76cb31e22f449d65e749e293963755ce817e07";
              }
              {
                recipe = "docs::deployments";
                bodySha256 = "d303544a1315de7e966fbd0ed1cb49328168f4d7f8604f1e581a1a06ac19b471";
              }
              {
                recipe = "docs::tail";
                bodySha256 = "c4ef254bbb443904cfec5ab171a5a2962a8e5c52190c83dfef5a1db75c195941";
              }
              {
                recipe = "docs::versions";
                bodySha256 = "e2b63aed727d26b81af4ce39d682269289ed8448cc84920c19b1c9f39b3bcc26";
              }
              {
                recipe = "drv-diff-rejudge";
                bodySha256 = "aaece71de4e637ab87082177b0b157345a9e75767cc6c52c58a35a15dc259d52";
              }
              {
                recipe = "drv-diff";
                bodySha256 = "9f1da330ae88808e7e04de373aecfb3052e0d68539b2bf35ac55f303886f3430";
              }
              {
                recipe = "eval-identity";
                bodySha256 = "d1c7da0e4fc401f0dc31e86b247deb77557fa4188169b3a917de330797f3ff1a";
              }
              {
                recipe = "secrets::ghsecrets";
                bodySha256 = "372b176eaf387d68030dc7bb2cb8edf2e6d63023d93e82c6ddb58ec8c877b139";
              }
              {
                recipe = "help";
                bodySha256 = "637f3904fc495a3ff0d2d8554fd2604cf7d6974d3d8ebf605f556e5643ebbdd9";
              }
              {
                recipe = "home-package-names";
                bodySha256 = "82e6e8cd32f202951757e1fa94fc1cbd4bda4e99d76d27d44acd82aebb15888d";
              }
              {
                recipe = "docs::install";
                bodySha256 = "099d7a1d754d04a98e54e4aa789d3e403419d2133422518c364a409a4e972b1c";
              }
              {
                recipe = "k3d::deploy";
                bodySha256 = "7f0d7e067180028b8559ce8975c68fddb23d4d40f24088789045ce2b271893e7";
              }
              {
                recipe = "k3d::down";
                bodySha256 = "b0edbee6ba59c19911be470caf7fc5cab33341c2f9c5f344da9e33392453c82f";
              }
              {
                recipe = "k3d::up";
                bodySha256 = "7071a0dc83d1c5277ff565ed02b128f3ad9935dfeca2eb979cad3402cd132a9a";
              }
              {
                recipe = "secrets::provision-bridge-key";
                bodySha256 = "b4d536156335ffbc256617a06844d4cf421d6304423cc205c3074dbd32e35ecf";
              }
              {
                recipe = "ci::renovate";
                bodySha256 = "118667f8f24265a050b12e44e9477f925e9585876941e35fa561c5a3b0c05be1";
              }
              {
                recipe = "test-integration";
                bodySha256 = "6644980492aa9cb2f2a216f48654ee4916545e8babc05b6987ddf9fc88f9e5ce";
              }
              {
                recipe = "docs::test-package";
                bodySha256 = "3a0ca824e6a9b6f6c7b386ff2ddfa69239051b7c19315c88aef84ba3fd6726c1";
              }
              {
                recipe = "test-quick";
                bodySha256 = "c9fd8b8918574c161d0d199df313a78d9a9fc64039a7015845dce48346e76e3d";
              }
              {
                recipe = "docs::topology-generate";
                bodySha256 = "f071616b8fcacd11dd07d7e1fc6bbfdc2f9ebd50d130229b936f991e3d376ad6";
              }
              {
                recipe = "update-package";
                bodySha256 = "0ec2c61c2dc33b1c64dab36f43ffd782e9d02cc72a8285d65a36ead19aaf7486";
              }
              {
                recipe = "secrets::validate";
                bodySha256 = "fb3655c70d15484ac84c19d113b5dfe1f22fb1fe36f0e0cffc5c676b68d15ab9";
              }
            ]
          );
          source = lib.fileset.toSource {
            root = ../..;
            fileset = lib.fileset.unions [
              ../../justfile
              (lib.fileset.maybeMissing ../../justfiles)
            ];
          };
          fixture = ./justfile-entry-points/fixture;
          judge = "${pkgs.python3.interpreter} ${./justfile-entry-points/judge.py}";
        in
        pkgs.runCommand "justfile-entry-points"
          {
            nativeBuildInputs = [ pkgs.just ];
            meta.description = "every justfile recipe is an entry point, or an exception pinned to its body";
          }
          ''
            export HOME=$TMPDIR
            just --justfile ${fixture}/justfile --dump --dump-format json > fixture.json
            ${judge} --dump fixture.json --exceptions ${fixture}/exceptions.json \
              --source-root ${fixture} > fixture-findings.txt
            if ! diff -u ${fixture}/expected.txt fixture-findings.txt; then
              echo "justfile-entry-points: the judge's findings on its fixture differ from expected.txt" >&2
              exit 1
            fi
            just --justfile ${source}/justfile --dump --dump-format json > tree.json
            ${judge} --dump tree.json \
              --exceptions ${pkgs.writeText "justfile-entry-points-exceptions.json" (builtins.toJSON exceptions)} \
              --source-root ${source} > findings.txt
            if [ -s findings.txt ]; then
              cat findings.txt >&2
              exit 1
            fi
            touch $out
          '';
    };
}
