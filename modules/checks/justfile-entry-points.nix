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
          exceptions = {
            "_bun-hold-scan" = "a36629071bf3db87808baf5e6ae476fefeda8f6b85d69ba334c0e38f52d2685e";
            "_json-cmd" = "c5466dfd24f934beb7b8df254e3e1790b25855fe5ceefb7095a094e901d3ae86";
            "activate-darwin" = "72b81147393c9608a2efd9842f8fbf38657f8e3b622d7d384eb473348b99dab1";
            "activate" = "4e741bcd0b81c8e9093f417a195b554cf5fa04d7e08ac749867965b1cdfbcc80";
            "agents-skills-index" = "cf2e74100d96e2963e9326b7927c837a60aed336e1e99927e7327653cb181967";
            "bun-bump-all" = "fe3a9a6ef15d2e2e113e10438d47f0fe2f3ef4d21a319dbeb5d73d2aeef0509a";
            "bun-holds" = "c09b42263781f08cfa0772b560730a505cf4d47d1f6555f71a763ee20db2acdf";
            "bun-repin-playwright" = "ca5053143b17382ba70e4560dd7d34810da35edd70909d7c019d058eb88a3cc1";
            "bun-update-latest-stable" = "b74a63d7692c2ea3d615800723933544c359f9474583912cd94affba87d897f9";
            "check-fast" = "fc856f71c404a812be26fe11470ab59f35a1d5ed0e4e9fd2234970b3af38f49a";
            "check-ifd" = "09263310c100ec80972e9440988d514ea86d2d02b5a9a6593f3ac49359e9f8ad";
            "check-secrets" = "b308ba8e7446de4fd9db04112fdc9c979cba864c1dd41241760709e41d120d84";
            "check-uncached-machine" = "b4cff776d5e521e6f7de779a9b405cce7ea90fdc2405c1a1c576900b167b141d";
            "check-uncached" = "48eef5ac9e2236232827cbd100534b2340b698bc2982946933ba30bb73a53fb6";
            "check" = "8454d15e8530cac91ff63ace4b4f8e0e848b7c8ff3cbc01f49a4183b7a5e8b3d";
            "comment-gate" = "9c0ec6da281f5495a5668691f98eaf01f212a91fbd7d572010e93cc6e7734c41";
            "diagrams-build" = "4047203b5cc97bb3ed9d8a334049ffd4c9e7185698659aca84ad8b1f8a4ac047";
            "diagrams-compile" = "7a1b0395e24ff64bdb7c7ba32ba609e6a1b4706a5a520329bfadd1c18e593d96";
            "diagrams-watch" = "04a16d9b45da02298dd51a777a7a253704ecef0b8ecfcd6ae9c2101a34b15e1d";
            "docs-build" = "061b6e8ce4ba22fecb12c6e61a061f27fd9ee6337ca011b0b60424f150962d6b";
            "docs-check" = "4cc99b4084511e6d14e84c23ea0bc4cea7f20d898d220a66a885611ce334daa5";
            "docs-deploy-preview" = "722cc09ed4e1fa36cdf9a308d8de758f60d6d33d675b9f8e90547711a9ae733e";
            "docs-deploy-production" = "b3b9de1bb7c3d512cd4a362dcb76cb31e22f449d65e749e293963755ce817e07";
            "docs-deployments" = "d303544a1315de7e966fbd0ed1cb49328168f4d7f8604f1e581a1a06ac19b471";
            "docs-dev" = "6f4c0677bdf4f5ca31b311922585cbe287c39f80393a4695a2345410c5d3d9da";
            "docs-format" = "18fe72a0250425b57feae15c8601267b0f572a00b04384188b21f9c423db8d81";
            "docs-lint" = "c6f8aa329de9dc48a6724480231ee24659fc30ff589bda164210c590237a0da4";
            "docs-preview" = "cd4fba9a09c9266c8696600cedd67acbf775c90d2a436da92c3ab3f58c768629";
            "docs-tail" = "c4ef254bbb443904cfec5ab171a5a2962a8e5c52190c83dfef5a1db75c195941";
            "docs-test-coverage" = "046d902f84abf26571ad2bc0d965dbde48874572c3ab9728a26dc3556d17c7e1";
            "docs-test-e2e-report" = "2b72e3f4cfec340e1271ca0467be66a9c5066060f12f07c2b5da71d42c41672b";
            "docs-test-e2e" = "4fe37b0f0dd232f559c8d3eb5c4b17337e6c9fd720965541967adc6f950f3514";
            "docs-test-unit" = "2fb42b5ad81c833cd9944b907527ccecb68cf27241c9b5a229a3069c20e58610";
            "docs-test" = "a85a5e38ba8c7eda0d64200def687fb1e3e4f830654bf89a9e74f6e4f6c1eed3";
            "docs-versions" = "e2b63aed727d26b81af4ce39d682269289ed8448cc84920c19b1c9f39b3bcc26";
            "drv-diff-rejudge" = "aaece71de4e637ab87082177b0b157345a9e75767cc6c52c58a35a15dc259d52";
            "drv-diff" = "9f1da330ae88808e7e04de373aecfb3052e0d68539b2bf35ac55f303886f3430";
            "eval-identity" = "d1c7da0e4fc401f0dc31e86b247deb77557fa4188169b3a917de330797f3ff1a";
            "ghsecrets" = "d2be7371dd3c110e1b698841cf3cc85b6271dd10ea984d28803ae7b9d1d887f4";
            "help" = "637f3904fc495a3ff0d2d8554fd2604cf7d6974d3d8ebf605f556e5643ebbdd9";
            "home-package-names" = "82e6e8cd32f202951757e1fa94fc1cbd4bda4e99d76d27d44acd82aebb15888d";
            "install" = "099d7a1d754d04a98e54e4aa789d3e403419d2133422518c364a409a4e972b1c";
            "k3d-deploy" = "09484a33d92001387ff2be878eadd5fdb01da25cdea326b9db6515469cce635b";
            "k3d-down" = "b0edbee6ba59c19911be470caf7fc5cab33341c2f9c5f344da9e33392453c82f";
            "k3d-up" = "d6a9207326c7ba6864340c18f45ad969503d85834908d7da5652cf1b70f83c3d";
            "provision-bridge-key" = "b4d536156335ffbc256617a06844d4cf421d6304423cc205c3074dbd32e35ecf";
            "release-package" = "517284cd0c4a03b4547d7df03744368fff3768ceb970972a2e5ffde219fed142";
            "renovate" = "1af37fdcafc8ce0e1175cb26e1e9c150307b45cb880f2948d59c3346da0254e2";
            "show" = "ebc52e8413104363e55847e8749c4d046ba1b5e7351b7e67cc7319f99bcb7fe9";
            "test-integration" = "6644980492aa9cb2f2a216f48654ee4916545e8babc05b6987ddf9fc88f9e5ce";
            "test-package" = "3a0ca824e6a9b6f6c7b386ff2ddfa69239051b7c19315c88aef84ba3fd6726c1";
            "test-quick" = "c9fd8b8918574c161d0d199df313a78d9a9fc64039a7015845dce48346e76e3d";
            "topology-generate" = "f071616b8fcacd11dd07d7e1fc6bbfdc2f9ebd50d130229b936f991e3d376ad6";
            "update-package" = "0ec2c61c2dc33b1c64dab36f43ffd782e9d02cc72a8285d65a36ead19aaf7486";
            "validate-secrets" = "59be85213690ebc5145faaddd7e58f158c2b3de4d43bdd41d32b6567b841fc94";
          };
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
