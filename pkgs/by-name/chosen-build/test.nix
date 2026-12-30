{ runCommand, chosen-build }:
runCommand "chosen-build-cases" { nativeBuildInputs = [ chosen-build ]; } ''
  bash ${./test.sh}
  touch $out
''
