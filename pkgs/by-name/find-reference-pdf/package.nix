{
  lib,
  writers,
  makeWrapper,
  runCommand,
  symlinkJoin,
  python3,
  fd,
  poppler-utils,
}:
let
  unwrapped = writers.writePython3Bin "find-reference-pdf" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./find_reference_pdf.py);
  finder = symlinkJoin {
    name = "find-reference-pdf";
    paths = [ unwrapped ];
    nativeBuildInputs = [ makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/find-reference-pdf \
        --prefix PATH : ${
          lib.makeBinPath [
            fd
            poppler-utils
          ]
        }
    '';
    meta = {
      description = "Find the PDF of a reference in a library of files named '<authors> <year> - <title>.pdf'";
      license = lib.licenses.asl20;
      mainProgram = "find-reference-pdf";
    };
  };
in
finder.overrideAttrs (old: {
  passthru = (old.passthru or { }) // {
    tests.matching =
      runCommand "find-reference-pdf-matching"
        {
          nativeBuildInputs = [ python3 ];
          FIND_REFERENCE_PDF = lib.getExe finder;
        }
        ''
          python3 ${./test_find_reference_pdf.py}
          touch $out
        '';
    tests.skill =
      runCommand "find-reference-pdf-skill"
        {
          nativeBuildInputs = [ python3 ];
          FIND_REFERENCE_PDF = lib.getExe finder;
          DOC_TO_MD_CMD_SKILL = ../../../modules/home/ai/plugins/document-authoring-and-visualization/.apm/skills/doc-to-md-cmd/SKILL.md;
          src = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              ./test_find_reference_pdf.py
              ./test_skill_fields.py
            ];
          };
        }
        ''
          cd $src
          python3 -B test_skill_fields.py
          touch $out
        '';
  };
})
