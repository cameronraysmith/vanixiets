# The script itself runs with a stand-in for gh, since the package puts the real one first.
{ runCommand, jq }:
runCommand "gh-queue-open-prs-cases" { nativeBuildInputs = [ jq ]; } ''
  bash ${./test.sh} ${./gh-queue-open-prs.sh}
  touch $out
''
