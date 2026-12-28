# veil

Veil checks and proves models of designs written in Lean, from [verse-lab/veil](https://github.com/verse-lab/veil).
The package holds Veil and the libraries it uses, compiled, with the Lean they were compiled by.

```bash
veil Model.lean
```

This is `lean` with those libraries: it prints what each run in the file found, and exits with 1 when a run found something else than the file says.

While you explore, leave out the `#guard_msgs` lines and each run prints its number or its violation.
Runs without a guard search at the same time, each with several threads, so give a limit on a shared host: `veil -j4 Model.lean` stays at about four cores.
`LEAN_NUM_THREADS=4` alone does not.

The package and its checks exist on x86_64-linux only.
On a Mac, use Veil through a Lake project that requires `https://github.com/verse-lab/veil` at the tag of the version in `pin.json`, with that Lean version in its `lean-toolchain`.

## A model as a check

On x86_64-linux:

```nix
self'.packages.veil.checkModel {
  name = "pending";
  model = ./Pending.lean;
}
```

The model file holds the design, its bounds and its runs, and above each run what it must find:

```lean
/-- info: ✅ No violation (explored 144 states) -/
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := false }

/-- error: ❌ Violation: safety_failure (violates: DoneMeansSent) -/
#guard_msgs (error, substring := true) in
#model_check interpreted { proc := Fin 2 } { design := doneFirst, maxCrash := 2, withIdle := false }
```

The second design is a planted fault.
A fault that is not found, a different number of states and a warning all fail the check.
So does a file that states no number of states or no fault, and a run without its expectation.
Every model needs at least one run that finds a violation: it is the proof that the runs can fail at all, because a model whose promises are always true, or whose steps never happen, passes every other run.
That Lean ran, and ran to the end of the file, is shown by a line that the check adds at the end and expects to see printed.

A pass and a violation have the two guards above and no others.
A `#temporal_check` that passes states its number too: `/-- info: ✅ No liveness violation (checked 1 properties, explored 141 product states) -/`.

`#temporal_check` follows only runs that go on while any step is possible, so a promise could rest on a step that nobody promised to take.
So a model with such a run needs a step that is always possible and changes nothing, and it is on in every `#temporal_check`:

```lean
action Idles {
  require withIdle = true
}
```

It is off in every `#model_check`, with `withIdle := false`, because with it no state would be a deadlock.

A run with `maxDepth` prints the same message as a complete search, so its expectation names the bound, and the check compares the two:

```lean
/-- info: ✅ No violation (explored 25 states) -/ -- to depth 5
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := retry, maxCrash := 0, withIdle := false } (maxDepth := 5)
```

Some things make a run see less than everything while its message stays the same, so the check refuses them:

- every command with `#` but `#gen_state`, `#gen_spec`, `#guard_msgs`, `#model_check` and `#temporal_check`: `#simulate` tries only some orders, `#mc_config` only builds, and after `#exit` Lean reads nothing more;
- every `set_option` but the limits `maxHeartbeats`, `maxRecDepth` and `synthInstance.maxSize`, and `veil.deferVCGeneration true`: with others Veil hides a warning or does not run the search;
- `state_constraint`, which drops states, and an own fingerprint or `Hashable` instance, which can make two states one; `Hashable` may stand only in a line with `deriving`;
- a `#temporal_check` without the name of its promise, because it passes over a promise declared with `(only := verify)`;
- a `/-` or `-/` in a line comment or a string that would hide a run from the check.

`set_option veil.deferVCGeneration true` before the module makes a model load faster: Veil then prepares nothing for proofs, which a run does not use.
It also leaves out the warning that an `assert` can fail in a state outside the bounds, so the check refuses it in a model with an `assert`.
The same warning is lost for a `require` in a called procedure, and that the check does not refuse; within the bounds a run still reports both as a violation.

These words are refused in comments too.
`test-models/Pending.lean` is a complete example.

A model is a program: Lean runs what the file says while it reads it.
Read a model from outside before you check it.

## A large model

A model whose runs take long has two lists of runs beside its steps, and a check for each:

```nix
short = veil.checkModel {
  name = "x";
  model = ./X.lean;
  runs = ./runs.lean;
};
large = veil.checkModel {
  name = "x-large";
  model = ./X.lean;
  runs = ./large-runs.lean;
  violationsIn = short;
};
```

`X.lean` holds everything up to `#gen_spec`, without the `end` of the module: the check adds that after the list.
A change of one list builds only its own check again, and any change of `X.lean` builds both.
A list holds only runs, what they must find, and comments, and the check refuses anything else.
Otherwise a list could close the module and open another one with other steps, and Veil would accept that.

A list in which no run finds a violation has to say where one is found, with `violationsIn`.
The evaluation fails unless that is a check of a list on the same `X.lean`.
The log of the large check names it.
Both have to be among the checks, because the large one does not build the short one.

A request that changes a step waits until the large runs are made again on the new steps.
Any other request finds their result in the cache, which proves that they were made on exactly these steps.

## What is left out

- Runs without the word `interpreted`: Veil translates those to C and compiles them in a Lake project with its own sources, which the package does not hold.
- The prover zipperposition, which the library lean-auto can call and Veil does not.

## Why Lean is not nixpkgs'

Compiled Lean libraries load only in the release that compiled them, and each release of Veil is made for one release of Lean and carries its number.
nixpkgs has one Lean, which is usually another one, so `lean.nix` takes the release build of the Lean project.
When nixpkgs' `lean4` has the version in `pin.json`, it can take its place.

## A new release

```bash
nix run .#realize-pin -- veil <version>
```

This moves four things together, all in `pin.json`: Veil, the Lean release of the same number, the libraries at the commits in Veil's `lake-manifest.json`, and the hashes of cvc5's archive.
The version of cvc5 is not Veil's, so it stands in the archive's address: when the library lean-cvc5 asks for another one, the build fails with a file it cannot find, and the address in `pin.json` is changed by hand to the one in lean-cvc5's `lakefile.lean`.

Run it on x86_64-linux and in a clone: the package does not exist on a Mac, and `realize-pin` fails in a linked git worktree.
Renovate opens a pull request for a new release only after someone approves it on the Dependency Dashboard (`modules/lib/renovate-rules.json`).
Models checked elsewhere in this repository are checked again with the new release, and one whose number of states changed shows it there.
