{
  lib,
  writeShellApplication,
  coreutils,
  git,
  imagemagick,
  liberation_ttf,
  likec4,
  qpdf,
}:
writeShellApplication {
  name = "planning-diagrams";
  runtimeInputs = [
    likec4
    coreutils
    git
    imagemagick
    qpdf
  ];
  inheritPath = false;
  text = ''
    title_font=${liberation_ttf}/share/fonts/truetype/LiberationSans-Regular.ttf
  ''
  + builtins.readFile ./planning-diagrams.sh;
  meta = {
    description = "Validate, serve and render the LikeC4 planning diagrams under docs/notes/planning";
    license = lib.licenses.mit;
    mainProgram = "planning-diagrams";
  };
}
