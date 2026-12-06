# Fails when the home of a sandbox setup profile reaches a graphical
# aggregate (flake.lib.graphicalHomeAggregates), and unless
# flake.lib.sandboxGraphicalProblems gives exactly the problems each
# synthetic graph names. A module cannot read its own import graph, so this
# rule is a check rather than one of `sandbox`'s assertions.
{
  config,
  lib,
  self,
  ...
}:
let
  inherit (config.flake.lib) sandboxGraphicalProblems;

  node = name: imports: {
    key = "vanixiets/homeManager/${name}";
    file = "modules/home/${name}/default.nix, via option flake.modules.homeManager.${name}";
    disabled = false;
    inherit imports;
  };
  sandbox = node "sandbox" [ ];
  cases = {
    clean = {
      graph = [
        sandbox
        (node "shell" [ ])
      ];
      expected = [ ];
    };
    development-gui = {
      graph = [
        sandbox
        (node "development-gui" [ ])
      ];
      expected = [
        "synthetic reaches the graphical aggregate development-gui, but a sandbox has no display"
      ];
    };
    linux-workstation-below = {
      graph = [
        sandbox
        (node "terminal" [ (node "linux-workstation" [ ]) ])
      ];
      expected = [
        "synthetic reaches the graphical aggregate linux-workstation, but a sandbox has no display"
      ];
    };
    disabled = {
      graph = [
        sandbox
        ((node "development-gui" [ ]) // { disabled = true; })
      ];
      expected = [ ];
    };
    no-sandbox = {
      graph = [ (node "shell" [ ]) ];
      expected = [
        "synthetic: sandbox is not among its named modules; either it is no sandbox home or namedModule in modules/lib/composition.nix no longer matches the module system's labels"
      ];
    };
  };
  mismatches = lib.mapAttrsToList (
    name: c:
    "synthetic graph ${name}: expected ${builtins.toJSON c.expected}, got ${builtins.toJSON (sandboxGraphicalProblems "synthetic" c.graph)}"
  ) (lib.filterAttrs (_: c: sandboxGraphicalProblems "synthetic" c.graph != c.expected) cases);

  problems = lib.concatMap (
    profile:
    let
      home = "${profile}@x86_64-linux";
    in
    sandboxGraphicalProblems home self.homeConfigurations.${home}.graph
  ) (lib.attrNames config.flake.lib.sandboxSetupProfiles);

  findings = mismatches ++ problems;
in
{
  perSystem =
    { pkgs, system, ... }:
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        sandbox-graphical-aggregates = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        sandbox-graphical-aggregates =
          pkgs.runCommand "sandbox-graphical-aggregates"
            {
              meta.description = "no sandbox setup profile's home reaches a graphical aggregate, and the rule gives each synthetic graph's problems";
            }
            ''
              ${lib.concatMapStrings (f: "echo ${lib.escapeShellArg f}\n") findings}
              ${lib.optionalString (findings != [ ]) "exit 1"}
              touch $out
            '';
      };
    };
}
