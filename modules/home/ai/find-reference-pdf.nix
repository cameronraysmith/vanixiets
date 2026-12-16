# find-reference-pdf serves the doc-to-md skills, which ask for PDF paths
# where it is absent, so it reaches only the homes that take the ai aggregate
# rather than every recipient of the skill corpus.
{ ... }:
{
  flake.modules.homeManager.ai-find-reference-pdf =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.find-reference-pdf ];
    };
}
