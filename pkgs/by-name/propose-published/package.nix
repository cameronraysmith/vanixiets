# propose-published: advance-deploy propose for a commit another program
# published, with that program's token or SSH key. An SSH target's host key must
# be in `knownHosts`, lines of ssh's known_hosts, empty by default.
# checks.x86_64-linux.propose-published-rehearsal runs it, and mutants built
# from `programText` and `advance-deploy`, against local bare repositories.
{
  lib,
  writeShellApplication,
  writeText,
  advance-deploy,
  coreutils,
  git,
  openssh,
  knownHosts ? "",
  programText ? builtins.readFile ./propose-published.sh,
}:
writeShellApplication {
  name = "propose-published";
  runtimeInputs = [
    advance-deploy
    coreutils
    git
    openssh
  ];
  text = ''
    known_hosts=${writeText "propose-published-known-hosts" knownHosts}
  ''
  + programText;
  meta = {
    description = "Propose for release a commit that another program published as main";
    license = lib.licenses.asl20;
    mainProgram = "propose-published";
  };
}
