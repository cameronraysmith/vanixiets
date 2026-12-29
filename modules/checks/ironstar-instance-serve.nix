# checks.x86_64-linux.ironstar-instance-serve: how a new build of ironstar
# comes to the data, with a stand-in for ironstar in place of the program
# (pkgs/by-name/ironstar-instance/test_serve.py). Each mutant leaves out one
# thing the order needs, and the case named beside it must fail.
{ lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      program = ../../pkgs/by-name/ironstar-instance/ironstar_instance.py;
      cases = ../../pkgs/by-name/ironstar-instance/test_serve.py;
      standIn = ../../pkgs/by-name/ironstar-instance/stand_in.py;
      mutants = {
        opensAtOnce = {
          from = "while not starts_from(instance):";
          to = "while False:";
          case = "test_rejected_while_it_waits";
        };
        triesOnTheKeptCopy = {
          from = "    copy_folder(kept, trial)";
          to = "    os.symlink(kept, trial)";
          case = "test_accepted";
        };
        servesNothingElse = {
          from = "    if own < form and (kept / str(own)).exists():";
          to = "    if False:";
          case = "test_going_back_needs_a_person";
        };
        marksBeforeItWaits = {
          from = "    if after != form:\n";
          to = "    write(versions / \"build\", build)\n    if after != form:\n";
          case = "test_killed_while_it_waits_and_after_the_mark";
        };
        takesAnySystem = {
          from = "return instance[\"description\"] in unit.read_text()";
          to = "return bool(start_up)";
          case = "test_rejected_while_it_waits";
        };
        trustsPart = {
          from = "    remove(new)\n    new.mkdir";
          to = "    new.exists() or new.mkdir";
          case = "test_half_a_copy_does_not_count";
        };
        copiesOnce = {
          from = "    remove(kept / str(form))\n    new.rename(kept / str(form))";
          to = "    (kept / str(form)).exists() or new.rename(kept / str(form))";
          case = "test_a_second_release_copies_anew";
        };
        keepsMark = {
          from = "    (versions / \"build\").unlink(missing_ok=True)\n";
          to = "";
          case = "test_return_cut_off_before_the_copy_is_whole";
        };
        takesAnyWord = {
          from = "if read(waiting) == os.environ.get(\"INVOCATION_ID\", \"none\"):";
          to = "if read(waiting):";
          case = "test_a_word_of_an_earlier_start_does_not_count";
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.ironstar-instance-serve = {
        class = "medium";
        measured = false;
      };
      checks.ironstar-instance-serve =
        pkgs.runCommand "ironstar-instance-serve" { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            python3 ${cases} ${program} ${standIn}
            ${lib.concatStrings (
              lib.mapAttrsToList (name: change: ''
                cp --no-preserve=mode ${program} ${name}.py
                substituteInPlace ${name}.py --replace-fail ${lib.escapeShellArg change.from} ${lib.escapeShellArg change.to}
                if python3 ${cases} ${name}.py ${standIn} Serve.${change.case} >${name}.log 2>&1; then
                  echo "FAIL: the mutant ${name} passed ${change.case}"
                  exit 1
                fi
                echo "ok: mutant ${name} rejected"
              '') mutants
            )}
            touch "$out"
          '';
    };
}
