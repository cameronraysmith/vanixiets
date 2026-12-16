# checks.x86_64-linux.doc-to-md-scripts runs the unit tests in
# doc-to-md-scripts/ against the scripts of the doc-to-md skill, with pandoc,
# on invented LaTeX sources, bibliographies, PDF text and Datalab output. The
# scripts and pandoc behave alike on every system, so the check is defined
# for x86_64-linux alone.
{ ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        doc-to-md-scripts = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        doc-to-md-scripts =
          pkgs.runCommand "doc-to-md-scripts"
            {
              nativeBuildInputs = [
                pkgs.python3
                pkgs.pandoc
              ];
              DOC_TO_MD_SCRIPTS = ../home/ai/plugins/document-authoring-and-visualization/.apm/skills/doc-to-md/scripts;
              tests = ./doc-to-md-scripts;
              meta.description = "The doc-to-md skill's scripts keep what pandoc drops from arXiv LaTeX sources";
            }
            ''
              export HOME=$TMPDIR
              cd $tests
              python3 -B -m unittest -v
              touch $out
            '';
      };
    };
}
