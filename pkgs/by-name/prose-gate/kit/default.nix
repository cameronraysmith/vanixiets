# Refuses a commit whose message, or whose new or changed Markdown or comments,
# break one of the project's rules for writing: the commit hooks `prose-gate`
# and `prose-gate-message`, the package `prose-gate`, and a check that tests it.
#
# The original is kit/prose-gate in the repository this comes from. A project
# that has to build alone holds a copy and sets `proseGate` in a file of its own
# beside it; the copy itself is not edited, the list of rules included. What is
# particular to the project stands in its .gitattributes, for paths that are not
# judged, and in .prose-exceptions. It needs the flake module of git-hooks.nix.
{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.proseGate;
in
{
  options.proseGate = {
    projectHas = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "crates/server";
      description = "A path that only the project's top directory holds. Inside a larger repository the gate then judges the project's files and no others.";
    };
  };

  config.perSystem =
    { pkgs, ... }:
    let
      prose-gate = pkgs.callPackage ./_package.nix { inherit (cfg) projectHas; };
    in
    {
      packages = { inherit prose-gate; };
      checks.prose-gate = prose-gate.tests.self-test;
      # No filter for files here: the gate names what it does not judge.
      pre-commit.settings.hooks.prose-gate = {
        enable = true;
        name = "prose-gate";
        entry = "${lib.getExe prose-gate} --hook";
        pass_filenames = true;
        verbose = true;
      };
      pre-commit.settings.hooks.prose-gate-message = {
        enable = true;
        name = "prose-gate-message";
        entry = "${lib.getExe prose-gate} --message";
        stages = [ "commit-msg" ];
      };
    };
}
