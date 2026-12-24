# checks.x86_64-linux.clan-cli-age: the clan CLI bundles an age that makes
# post-quantum keys by default and writes mlkem768p256tagv2 stanzas, 1.4.0 or
# later, and every consumer takes the clan-cli package. Evaluation reads the
# age from the CLI's wrapper, and holds clan-update-ask's and the terranix
# wrapper's scripts to exactly the clan-cli package's derivation.
# The dev shell, fleet-deployer and the nix-builders dispatcher are held only
# by a scan of lib/, modules/ and pkgs/ for an uncommented line naming
# clan-core's packages outside pkgs/by-name/clan-cli and this file; the scan
# matches text, so a spelling such as `inherit (inputs.clan-core) packages;`
# escapes it.
{
  inputs,
  self,
  lib,
  ...
}:
let
  root = ../..;
  allowed = [
    "modules/checks/clan-cli-age.nix"
    "pkgs/by-name/clan-cli/package.nix"
  ];
  relative = file: lib.removePrefix "${toString root}/" (toString file);
  takesClanCorePackages =
    line:
    let
      text = lib.head (builtins.match "[[:space:]]*(.*)" line);
    in
    !lib.hasPrefix "#" text && builtins.match ".*clan-core'?\\.packages.*" text != null;
  sources =
    map
      (file: {
        rel = relative file;
        text = builtins.readFile file;
      })
      (
        lib.filter (file: lib.hasSuffix ".nix" (toString file)) (
          lib.concatMap lib.filesystem.listFilesRecursive [
            (root + "/lib")
            (root + "/modules")
            (root + "/pkgs")
          ]
        )
      );
  takerProblems =
    files:
    map (f: "${f.rel} takes clan-core's packages; take the clan-cli package instead") (
      lib.filter (
        f: !lib.elem f.rel allowed && lib.any takesClanCorePackages (lib.splitString "\n" f.text)
      ) files
    );
  derivationsNamed =
    pattern: value:
    lib.filter (path: builtins.match ".*/[a-z0-9]{32}-${pattern}\\.drv" path != null) (
      builtins.attrNames (builtins.getContext (toString value))
    );
  minimumAge = "1.4.0";
  ageProblems =
    cli:
    let
      found = derivationsNamed "age-[0-9][^/]*" cli.drvAttrs.makeWrapperArgs;
      version = drv: builtins.head (builtins.match ".*/[a-z0-9]{32}-age-(.*)\\.drv" drv);
    in
    lib.optional (
      builtins.length found != 1 || lib.any (drv: lib.versionOlder (version drv) minimumAge) found
    ) "clan-cli's wrapper takes ${builtins.toJSON found}, not one age of ${minimumAge} or later";
  consumerProblems =
    {
      name,
      script,
      cli,
    }:
    let
      found = derivationsNamed "clan-cli" script.drvAttrs.text;
    in
    lib.optional (
      found != [ cli.drvPath ]
    ) "${name} carries ${builtins.toJSON found}, not the clan-cli package ${cli.drvPath}";
in
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      cli = config.packages.clan-cli;
      mutantCli = inputs.clan-core.packages.${system}.default.override {
        age = pkgs.age.overrideAttrs {
          version = "1.3.2";
          __intentionallyOverridingVersion = true;
        };
      };
      terraformWrapper = config.terranix.terranixConfigurations.terraform.result.terraformWrapper;
      consumer = name: script: {
        judge = case: consumerProblems case.args;
        args = { inherit name script cli; };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.clan-cli-age.class = "small";
      checks.clan-cli-age = self.lib.mkJudgeCheck pkgs {
        name = "clan-cli-age";
        judge = case: ageProblems case.cli;
        cases = {
          bundledAge = {
            inherit cli;
            problems = 0;
          };
          olderAge = {
            cli = mutantCli;
            problems = 1;
          };
          clanUpdateAsk = consumer "clan-update-ask" config.packages.clan-update-ask // {
            problems = 0;
          };
          clanUpdateAskOtherCli =
            consumer "clan-update-ask" (config.packages.clan-update-ask.override { clan-cli = mutantCli; })
            // {
              problems = 1;
            };
          terraformWrapper = consumer "the terranix wrapper" terraformWrapper // {
            problems = 0;
          };
          terraformWrapperOtherCli =
            consumer "the terranix wrapper" (
              terraformWrapper.overrideAttrs (old: {
                text = builtins.replaceStrings [ "${cli}" ] [ "${mutantCli}" ] old.text;
              })
            )
            // {
              problems = 1;
            };
          noTaker = {
            judge = case: takerProblems case.files;
            files = sources;
            problems = 0;
          };
          plainTaker = {
            judge = case: takerProblems case.files;
            files = sources ++ [
              {
                rel = "modules/mutant.nix";
                text = "{ inputs', ... }: { packages = [ inputs'.clan-core" + ".packages.default ]; }\n";
              }
            ];
            problems = 1;
          };
          commentedTaker = {
            judge = case: takerProblems case.files;
            files = [
              {
                rel = "modules/mutant.nix";
                text = "# inputs.clan-core" + ".packages.default\n";
              }
            ];
            problems = 0;
          };
        };
      };
    };
}
