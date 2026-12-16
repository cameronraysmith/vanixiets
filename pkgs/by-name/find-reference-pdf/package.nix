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
      license = lib.licenses.mit;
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
  };
})
