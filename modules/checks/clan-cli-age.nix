# checks.x86_64-linux.clan-cli-age: the clan CLI carries this flake's
# nixpkgs' age, not the older one clan-core bundles from its own nixpkgs, and
# every consumer takes it. Evaluation holds the CLI's wrapper to exactly the
# age derivation of `pkgs`, and clan-update-ask's and the terranix wrapper's
# scripts to exactly the clan-cli package's derivation. It also holds the age
# of clan-core's own nixpkgs to an older version than `pkgs.age`, so that the
# override in pkgs/by-name/clan-cli is re-examined once clan-core catches up.
# The dev shell, fleet-deployer and the nix-builders dispatcher are held only
# by a scan of lib/, modules/ and pkgs/ for an uncommented line naming
# clan-core's packages outside pkgs/by-name/clan-cli; the scan matches text,
# so a spelling such as `inherit (inputs.clan-core) packages;` escapes it.
{
  inputs,
  self,
  lib,
  ...
}:
let
  root = ../..;
  allowed = [ "pkgs/by-name/clan-cli/package.nix" ];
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
  ageProblems =
    { cli, age }:
    let
      found = derivationsNamed "age-[0-9][^/]*" cli.drvAttrs.makeWrapperArgs;
    in
    lib.optional (
      found != [ age.drvPath ]
    ) "clan-cli's wrapper takes ${builtins.toJSON found}, not nixpkgs' age ${age.drvPath}";
  versionProblems =
    { clanCoreAge, age }:
    lib.optional (!lib.versionOlder clanCoreAge.version age.version)
      "clan-core's nixpkgs has caught up: its age ${clanCoreAge.version} is not older than nixpkgs' age ${age.version}; re-examine the override in pkgs/by-name/clan-cli, this check and that package's README.md";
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
      mutantCli = cli.override { age = pkgs.age.overrideAttrs { clanCliAgeMutant = true; }; };
      terraformWrapper = config.terranix.terranixConfigurations.terraform.result.terraformWrapper;
      consumer = name: script: {
        judge = case: consumerProblems case.args;
        args = { inherit name script cli; };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.clan-cli-age = {
        class = "medium";
        measured = false;
      };
      checks.clan-cli-age = self.lib.mkJudgeCheck pkgs {
        name = "clan-cli-age";
        judge = case: ageProblems case.args;
        cases = {
          nixpkgsAge = {
            args = {
              inherit cli;
              inherit (pkgs) age;
            };
            problems = 0;
          };
          otherAge = {
            args = {
              cli = mutantCli;
              inherit (pkgs) age;
            };
            problems = 1;
          };
          clanCoreAgeOlder = {
            judge = case: versionProblems case.args;
            args = {
              clanCoreAge = inputs.clan-core.inputs.nixpkgs.legacyPackages.${system}.age;
              inherit (pkgs) age;
            };
            problems = 0;
          };
          clanCoreAgeCaughtUp = {
            judge = case: versionProblems case.args;
            args = {
              clanCoreAge = pkgs.age;
              inherit (pkgs) age;
            };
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
