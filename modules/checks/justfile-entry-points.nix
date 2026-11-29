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
                recipe = "bun::_json-cmd";
                bodySha256 = "c5466dfd24f934beb7b8df254e3e1790b25855fe5ceefb7095a094e901d3ae86";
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
                recipe = "help";
                bodySha256 = "637f3904fc495a3ff0d2d8554fd2604cf7d6974d3d8ebf605f556e5643ebbdd9";
              }
              {
                recipe = "docs::install";
                bodySha256 = "099d7a1d754d04a98e54e4aa789d3e403419d2133422518c364a409a4e972b1c";
              }
              {
                recipe = "docs::test-package";
                bodySha256 = "3a0ca824e6a9b6f6c7b386ff2ddfa69239051b7c19315c88aef84ba3fd6726c1";
              }
              {
                recipe = "nix::check-quick";
                bodySha256 = "cd03dc77af1af02febab7aee3abf89e220fb4e579a15b399bf6479db2f6bc33f";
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
