# checks.x86_64-linux.llm-agents-packages: only modules/nixpkgs/overlays/llm-agents.nix
# reads the llm-agents input's package set (why: that file's header). A scan of
# lib/, modules/ and pkgs/ fails on an uncommented line naming the input's
# `packages` or `legacyPackages` elsewhere. It matches text, so a reach through
# another binding of the input escapes it: `inherit (inputs.llm-agents)
# packages;`, `with inputs.llm-agents;`, `la = inputs.llm-agents;` then
# `la.packages`, or an interpolated attribute name.
{ self, lib, ... }:
let
  root = ../..;
  allowed = [ "modules/nixpkgs/overlays/llm-agents.nix" ];
  relative = file: lib.removePrefix "${toString root}/" (toString file);
  readsPackages =
    line:
    let
      text = lib.head (builtins.match "[[:space:]]*(.*)" line);
    in
    !lib.hasPrefix "#" text
    && builtins.match ".*llm-agents\"?'?\\.(packages|legacyPackages)([^A-Za-z0-9_'-].*)?" text != null;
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
  problems =
    files:
    map (f: "${f.rel} reads the llm-agents input's packages; take pkgs.llm-agents.<name> instead") (
      lib.filter (f: !lib.elem f.rel allowed && lib.any readsPackages (lib.splitString "\n" f.text)) files
    );
  mutant = text: [
    {
      rel = "modules/mutant.nix";
      inherit text;
    }
  ];
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.llm-agents-packages = {
        class = "medium";
        measured = false;
      };
      checks.llm-agents-packages = self.lib.mkJudgeCheck pkgs {
        name = "llm-agents-packages";
        judge = case: problems case.files;
        cases = {
          noReader = {
            files = sources;
            problems = 0;
          };
          plainReader = {
            files =
              sources ++ mutant ("{ inputs, system, ... }: inputs.llm-agents" + ".packages.\${system}.omp\n");
            problems = 1;
          };
          primedReader = {
            files = mutant ("{ inputs', ... }: [ inputs'.llm-agents" + ".packages.omp ]\n");
            problems = 1;
          };
          quotedLegacyReader = {
            files = mutant ("{ inputs, ... }: inputs.\"llm-agents\"" + ".legacyPackages\n");
            problems = 1;
          };
          commentedReader = {
            files = mutant ("# inputs.llm-agents" + ".packages.\${system}.omp\n");
            problems = 0;
          };
          overlayAccess = {
            files = mutant "{ pkgs, ... }: pkgs.llm-agents.omp\n";
            problems = 0;
          };
        };
      };
    };
}
