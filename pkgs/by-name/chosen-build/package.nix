# chosen-build: starts exactly the build that a release names, without the
# release saying where it is. For an app whose code is not public: its builds
# lie in the public cache, where whoever knows a store path can fetch it, so
# public text names a build by the SHA-256 of its store path.
#
# - `keep <roots> <program>` holds the build of a program that starts now against
#   the garbage collector, and the nine before it.
# - `name <program>` says a build's name.
# - `choose <link> <name> <program in the build> <database> <copies> <candidate>...`
#   runs before the start, while nothing has the database open. It looks for the
#   named build among the candidates, copies the database aside and sets the
#   link to it. Where that fails the link stays, and it says so and succeeds; it
#   fails only when there is nothing to start. CHOSEN_BUILD_READS is a program
#   that gets the build's store path and a folder with another copy of the
#   database, and fails where the build cannot read that; the link stays then.
# - `accepted <name>` says whether the host starts from a system that names the
#   build. CHOSEN_BUILD_START_UP is the file of modules/nixos/start-up-system.nix
#   and CHOSEN_BUILD_UNIT the unit that names it; `choose` waits for it with them.
#
# No output holds a store path. A link lies in /nix/var/nix/gcroots, so that it
# holds its build too.
{
  lib,
  callPackage,
  coreutils,
  findutils,
  gnugrep,
  writeShellApplication,
}:
let
  chosen-build = writeShellApplication {
    name = "chosen-build";
    runtimeInputs = [
      coreutils
      findutils
      gnugrep
    ];
    text = builtins.readFile ./chosen-build.sh;
    passthru.tests.cases = callPackage ./test.nix { inherit chosen-build; };
    meta = {
      description = "Start exactly the build that a release names by the SHA-256 of its store path";
      license = lib.licenses.asl20;
      mainProgram = "chosen-build";
    };
  };
in
chosen-build
