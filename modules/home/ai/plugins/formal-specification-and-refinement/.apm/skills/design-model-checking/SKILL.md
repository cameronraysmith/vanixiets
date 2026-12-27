---
name: design-model-checking
description: >-
  Check a protocol's design before its code: model the steps, crashes, restarts and competing processes in Veil (Lean 4), and let its checker try the orders of events. Use when correctness depends on order, on a crash between two steps, or on several processes or machines, and again for every proposed remedy. Not for a single calculation, nor to test finished code.
---

# Check a design by trying every order of its events

A model is a short program that describes a design as steps, each of which changes a small state.
A model checker runs the steps in every order the model allows and reports the first order that breaks a promise.
Reading a design finds many faults; the checker finds orders nobody thought of, and it tests the remedies too.
A pass is about the design only, within the model's bounds and assumptions, and never about the code.

## When to write one

Write a model before the code when both hold:

- Several processes, or one that may die and start again, change the same thing in more than one step.
- A wrong order loses data, does something twice that must happen once, or leaves something that is costly to repair.

Do not write one for a single calculation, for a change that one transaction makes whole, or to test code that exists.
For those, `preferences-validation-assurance`, "How far to verify a promise", says which evidence to use.

First write one page in prose: the steps of each process, the promises, and the assumptions.
If that page shows that only one order is possible, stop there.

## From prose to a model

1. **State.** List what is stored and survives a crash, such as records, files and what the outside world has already done, apart from what a process only remembers.
2. **Steps.** Give every process its own list of steps, and let any process take its next step at any time.
   One step is what the real system does indivisibly, such as one transaction or one atomic file rename.
   When unsure whether two effects are indivisible, make them two steps.
   An action outside the store and the record of it are always two steps.
3. **Slow process.** Make reading a value and acting on it two steps, unless the real system does both under one lock or in one transaction.
   Other processes can then act in between and make the reading out of date.
   A time limit, such as a lock that expires, is a step of its own that may happen at any moment, also while the holder is only slow.
4. **Crash.** Let a process crash between any two steps: it loses what it remembered, the stored state stays, and a request it already sent may still arrive.
5. **Restart.** Make the restart a separate step that begins where the real program begins, so that others can act before it.
   If the program can be started twice, use two processes that run the same steps.
6. **Other failures.** Add a step for each further failure the design claims to survive, such as a refused write or a lost answer, and list the rest as left out.

Name each step after the sentence of the design it stands for.
If the design does not say what happens in some state, you have found a gap: ask or decide, and write the answer into the design before the model.

In Veil, a step is an `action`, written as a small program: `require` says when it can be taken, `:=` changes a value, and what is not mentioned stays as it is.
The whole action is one indivisible step, but its lines are done one after the other, so a line sees what the line before it changed.

## Write the promises

Above each promise, write a comment that names the requirement it stands for.
If no requirement says it, ask whether one is missing; a check of the model's own shape, such as the range of a variable, says that it is no promise.

- **"This never happens"** is a `safety [Name]` clause: a formula that must be true in every state.
- **"This happens in the end"** is a `temporal [Name]` clause, with `◇` before what must happen.
  It needs a fairness condition for each step, `∀ p, 𝒲ℱ (Read p)`, written before the arrow of the formula, which says that a step that stays possible is taken eventually.
  A step that becomes possible again and again, but not permanently, such as taking a lock that others also take, needs strong fairness, which Veil writes `𝒮ℱ`.
  With `𝒲ℱ` the checker reports that the process may wait for ever, which is a false alarm if the real lock serves everyone in the end.
  Both kinds of fairness are assumptions about the world (`preferences-requirements-engineering`): write them down, check that the real system earns them, and give none to crashes.
  Such a promise also needs the step `Idles` ("Run the check"), so that a run may stand still.
- **"This change never happens"** is also a `temporal` clause: `□ (⌜ entry = done ⌝ → ◯ ⌜ entry = done ⌝)` says that no step takes the record away from "done".

Compare each formula with its sentence: name a run that the sentence forbids and check that the formula forbids it too, because a formula can be weaker than its sentence.
Write at least one promise that something happens in the end, because a design that does nothing keeps all the others.

**Give every model a `termination` clause**, which says what the intended end of a run is, such as `termination [allEnded] ∀ p, pc p = ended`.
Without this clause Veil reports no deadlock: a model whose restart had been taken away, so that every run got stuck, passed.
With the clause the same model ended in `error: ❌ Violation: deadlock`, with the steps that led to the stuck state, and the intended end needs no step of its own.

## Choose small bounds and say them

Start with one request, two processes and one or two crashes.
Two crashes matter because a remedy must also survive a crash during its own recovery.
Then raise each bound by one, separately, as far as the run stays short, and see that the verdict stays the same.
Write the bounds at the top of the model and beside every result: "holds for two processes and two crashes", never "holds".
A random simulation, or a run that was stopped or hit a limit, has not tried every order; report it as such.

Give the number of processes at the run, such as `proc := Fin 3`, and set every other bound with a constant inside the steps, such as `crashes < maxCrash`.
Do not use a `state_constraint`: it drops states without saying so, and can make the result on a temporal promise wrong.

## Read a counterexample and change the design

1. Retell the trace in the design's words, one sentence for each step, and find the first step after which the promise could no longer be kept.
   For a broken `safety` promise Veil names the step that led to each state.
   For a broken `temporal` promise it prints a beginning (`Stem`) and a loop that repeats for ever, without the names of the steps; read them from the next step of each process.
2. Decide which is wrong.
   If the real system cannot take that step, correct the model and say why; if the promise asks too much, take it back to whoever owns the requirement; otherwise the design is at fault.
3. Never make the trace go away by lowering a bound, removing a failure or weakening a promise.
4. Try the run again with one process, and again without crashes, to see what the fault needs.
   A fault that one process and one crash can cause is not repaired by a lock between processes.
5. Change the design first, then the model.
6. **Check the remedy like a new design:** all promises, all failures, the same bounds or larger.
   A remedy often keeps the promise it was made for and breaks another.
7. Keep the refuted design as a variant in the model, with the promise it must break, so that nobody proposes it again unseen.

`references/worked-example.md` goes through this once: a program that writes "pending", acts and writes "done", two remedies that fail, one of them unseen at first because a formula was too weak, a remedy that holds, and the complete model to start from.

## Rules for every checked model

1. **Each promise has a planted fault that breaks it.**
   Plant it as a variant of the design, run it, and see the checker name that promise.
   A promise that no variant breaks shows nothing: the model may never reach the state that matters.
   For a promise that something happens in the end, one planted fault takes away a fairness condition it needs.
   Where a promise reads a flag that a forbidden step sets, the step sets it by what it did, never by the name of the planted fault.
   Otherwise the fault is found and the good design is not checked.
2. **Each promise names the requirement it stands for.**
3. **The model names the source files it describes, and is run again when one of them changes.**
   Before there is code, it names the design document; add the files with the first commit of the code, and let the project's checks run the model whenever one of them changes.
   If the code now takes other steps, change the model in the same change.
4. **The model says at its top what it leaves out, what it assumes, and its bounds.**
5. **A pass never marks a promise as kept by the code.**
   Report it as "checked in the design only", in the words of `preferences-validation-assurance`.

[Omnigraph's models](https://github.com/ModernRelay/omnigraph/tree/68b7e7e8/verification/tla), written for another checker, show these rules at work.
In those models, each configuration states the result it expects, a file lists the sources a model describes, and a script refuses a promise that has neither a planted fault nor a stated reason for having none.

## Tools

Write the model in [Veil](https://github.com/verse-lab/veil), a framework in Lean 4 that checks a model and can also prove statements about it.
It never reads the code.
The commands, figures and traps below were tried with Veil at its tag `v4.36.0` on Lean 4.36.0, except where the text says otherwise.
A model that already exists in TLA+ stays until its Veil version finds the same planted faults.

### Run the check

Model, bounds, planted faults and expected results stand in one Lean file, and building that file is the check:

```lean
/-- info: ✅ No violation (explored 144 states) -/
#guard_msgs in
#model_check interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := false }

/-- info: ✅ No liveness violation (checked 1 properties, explored 141 product states) -/
#guard_msgs in
#temporal_check [Finishes] interpreted { proc := Fin 2 } { design := guarded, maxCrash := 2, withIdle := true }
```

- `#model_check` tries every order for all `safety` promises and, if the model has a `termination` clause, for deadlocks.
  `#temporal_check [Name]` tries one `temporal` promise.
- The first braces give the number of processes, always as `Fin n`, and the second the constants, here the variant of the design, the number of crashes and `withIdle`, which is explained below.
- `interpreted` is enough for small bounds.
  Without the word, Veil translates the model to a program in the background, which is for large ones; this is from its guide.
- **A run that must pass stands under `#guard_msgs in`**, which compares the whole of what the run reports with the comment above it, so another number of states or a warning fails it.
- **A planted fault stands under `#guard_msgs (error, substring := true) in`**, and its comment names the promise it must break, such as `error: ❌ Violation: safety_failure (violates: AtMostOnce)`.
  The guard also swallows the trace of the fault it expects: to read the trace, take away the comment and the `#guard_msgs` line above that run and run `lake env lean Pending.lean`.
- **A search with `(maxDepth := N)` prints the same message as a complete one**, so its comment ends with the bound, `-- to depth N`, after the closing `-/`.

`lake build` ends with 0 when every run found what stands above it, and otherwise with 1.
Status 1 alone does not say what is wrong; read the message.
"Docstring on `#guard_msgs` does not match generated message" means that a run found something else than expected.
A deadlock is a finding about the design: a state from which nothing can go on, reported as `❌ Violation: deadlock` with the steps that led there, as for a broken `safety` promise.
If that state is an intended end, the `termination` clause must include it.

**Give every model a step that is always possible and changes nothing**, switched on by a constant for `#temporal_check` and off for `#model_check`:

```lean
immutable individual withIdle : Bool

action Idles {
  require withIdle = true
}
```

`#temporal_check` follows only runs that go on while any step is possible, so without this step a promise about the end can rest on a step for which you wrote no fairness condition.
A state with no possible step is repeated for ever; this is from Veil's guide.
It was also seen in a run of the worked example without the step: Veil printed the fault of its first remedy, `claim`, as a loop of the one state in which both processes had ended.
`#model_check` runs without the step, because with it no state is without a next step and a deadlock would never be reported.
So every run sets the constant: `withIdle := true` at `#temporal_check` and `withIdle := false` at `#model_check`.
A planted fault shows what the step is for.
In the worked example this is `FinishesUnaided`, a formula without the fairness condition for the restart: without the step it passes with 18 product states, and with the step Veil reports a violation.

On x86_64-linux, the repository that holds this skill has a package `veil` (`pkgs/by-name/veil`), which holds Veil compiled with its Lean and makes a model file a check without a Lake project; inside that repository it is called like this:

```nix
self'.packages.veil.checkModel {
  name = "pending";
  model = ./Pending.lean;
}
```

That check takes the two guards above and no others, and compares the bound of a run to depth N with its comment.
It demands an expectation above every run, a name at every `#temporal_check` and at least one run that finds a violation, and it refuses what lets a run see less than everything, such as `state_constraint` and `#exit`.
In a model with a `#temporal_check` it also demands the action `Idles`, letter for letter as above, `withIdle := true` at every `#temporal_check` and `withIdle := false` at every `#model_check`.
It does not see another step that reads `withIdle`, so let only `Idles` read it.
It runs only searches with `interpreted`; the package's README has the whole list.
A project that takes that repository as a flake input reaches the same function as `packages.x86_64-linux.veil.checkModel`; this was evaluated, not built.

`set_option veil.deferVCGeneration true` before the module makes a model load faster, because Veil then prepares nothing for proofs, which a run does not use.
One large model then took 63 seconds in place of 122, with every verdict and every number of states the same.
The option also leaves out the warning that an `assert` can fail in a state outside the bounds, so the check refuses the option in a model with an `assert`.

**No second checker confirms Veil's verdict.**
Two things stand in its place, and only in part: the planted faults, which show that the checker can find what each promise forbids, and the number of states explored, which is written above every run that must pass, `#temporal_check` included.
Keep both in the file, so that every run checks them again.
If the number differs from the expected one, the result decides nothing until you know why.
By its source, Veil also keeps only a fingerprint of 63 bits for each state, so two states with the same fingerprint would hide one of them.

### What a project needs

- **The release:** each release of Veil carries the number of the Lean it is for.
  Name that Lean in `lean-toolchain` and Veil's tag in `lakefile.toml`, as `references/worked-example.md` shows, and commit `lake-manifest.json`, which pins Veil and the libraries below it to commits.
  Nobody then depends on what happens to be installed.
- **Two solvers that the build fetches:** cvc5 1.3.2 and zipperposition 2.1, beside the git repositories.
- **Something other than GNU `tar` to unpack them**, because it cannot read these zip files: on Linux `unzip` must be there, on a Mac the system's own `tar` does it.
- **A real `clang` before Lean's directory in `PATH`**, because the compiler that comes with Lean has no C++ headers.
- **Space and time:** 1.9 GB in the project once built, besides Lean's own toolchain, and 2 minutes for the first build from nothing (8 minutes of processor time).
  The worked example then takes 8 to 14 seconds and 1.3 GB of memory; most of that time prepares the model, which happens once for each file.

These figures come from one Mac.
On x86_64-linux the package's check runs the worked example, 20 runs, in about half a minute.

### Traps

- **Read a model from outside before you build it, because a model is a program.**
  A Lean file can start any program while it is built, with the rights of whoever builds it.
- **A `temporal` promise that Veil cannot make checkable gives only a warning**, "is only proved, since its model-checking definition fails to elaborate".
  Give every one a run that names it, `#temporal_check [Finishes]`; a missing one is then an error.
- **`#temporal_check` follows only runs that go on while any step is possible**, so a promise about the end can rest on a step for which you wrote no fairness condition.
  Give the model the step `Idles` that "Run the check" describes, switched on for `#temporal_check` and off for `#model_check`.
- `interpreted` stands after the name of the promise: `#temporal_check [Finishes] interpreted ...`.
- `rec` and `without` cannot be names, and an enumeration should not contain `none`, because Lean uses all three.

### A promise without bounds

A proof is a later step, only for a promise that must hold without bounds and is worth it.
Veil can prove the promises of the same model for any number of processes, with `#check_invariants`; that command has not been tried here.
A proof is about the design too, and never about the code.

## Afterwards, in the code

- For every counterexample and every planted fault of order, write a test that forces that order in the real code.
  In that test, stop the process between the two steps and start it again, or hold one process after its reading until the other has finished.
  See the test fail on code that has the fault.
- Test the assumptions against the real thing, for instance that the receiver does ignore a repeated key; the model took them as given.
- Compare the code with its specification as `refinement-driven-development` describes; a checked model does not replace that.
- Leave behind the model, a run for each variant with its expected result, and one line in the design that names the promises checked, the bounds and what is left out.
