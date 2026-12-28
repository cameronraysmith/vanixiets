# Which changes give a check of a model in two lists another derivation, and
# which calls are refused. The example is cut into steps and runs for it.
{
  lib,
  checkModel,
  runCommand,
}:
let
  mark = "/-! ## The runs";
  example = lib.splitString mark (builtins.readFile ./test-models/Pending.lean);
  steps = lib.head example;
  runs = mark + lib.removeSuffix "\nend Pending\n" (lib.last example);
  passing = ''
    /-- info: ✅ No violation (explored 144 states) -/
    #guard_msgs in
    #model_check interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := false }
  '';

  check =
    {
      model ? steps,
      list ? runs,
      ...
    }@args:
    checkModel (
      {
        name = "pending-short";
        model = builtins.toFile "steps.lean" model;
        runs = builtins.toFile "runs.lean" list;
      }
      // removeAttrs args [
        "model"
        "list"
      ]
    );
  large =
    args:
    check (
      {
        name = "pending-large";
        list = passing;
        violationsIn = check (removeAttrs args [ "list" ]);
      }
      // args
    );

  step =
    let
      old = "effects := effects + 1";
    in
    lib.throwIfNot (lib.hasInfix old steps) "the steps hold no `${old}`" (
      lib.replaceStrings [ old ] [ "effects := effects + 2" ] steps
    );

  same = a: b: a.drvPath == b.drvPath;
  refused = call: !(builtins.tryEval call.drvPath).success;
  claims = {
    "a step changes the short check" =
      !same (check { }) (check {
        model = step;
      });
    "a step changes the large check" =
      !same (large { }) (large {
        model = step;
      });
    "a short list changes its own check" =
      !same (check { }) (check {
        list = runs + "\n-- more";
      });
    "a short list leaves the large check as it is" = same (large { }) (large {
      violationsIn = check { list = runs + "\n-- more"; };
    });
    "a large list changes its own check" =
      !same (large { }) (large {
        list = passing + "\n-- more";
      });
    "a partner with other steps is refused" = refused (large {
      violationsIn = check { model = step; };
    });
    "a partner that has a partner is refused" = refused (large {
      violationsIn = large { };
    });
    "a partner without a list is refused" = refused (large {
      violationsIn = checkModel {
        name = "pending";
        model = ./test-models/Pending.lean;
      };
    });
    "a partner for a whole file is refused" = refused (checkModel {
      name = "pending";
      model = ./test-models/Pending.lean;
      violationsIn = check { };
    });
  };
  broken = lib.attrNames (lib.filterAttrs (_: holds: !holds) claims);
in
{
  lists = runCommand "veil-test-lists" { inherit broken; } ''
    if [ -n "$broken" ]; then
      echo "FAIL, does not hold: $broken" >&2
      exit 1
    fi
    echo "${toString (lib.length (lib.attrNames claims))} claims hold" | tee "$out"
  '';
  large-list = large { };
}
