---
name: design-model-checking
description: >-
  Check a protocol's design before its code: model the steps, crashes, restarts and competing processes in TLA+, and let a checker try the orders of events. Use when correctness depends on order, on a crash between two steps, or on several processes or machines, and again for every proposed remedy. Not for a single calculation, nor to test finished code.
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

## Write the promises

Above each promise, write a comment that names the requirement it stands for.
If no requirement says it, ask whether one is missing; a check of the model's own shape, such as the range of a variable, says that it is no promise.

- **"This never happens"** is an `INVARIANT`: a formula that must be true in every state.
- **"This happens in the end"** is a temporal property, listed under `PROPERTY`.
  It needs a fairness condition, `WF_vars(Step(p))`, which says that a step that stays possible is taken eventually.
  A step that becomes possible again and again, but not permanently, such as taking a lock that others also take, needs strong fairness, `SF_vars(TakeLock(p))`.
  With `WF_vars` the checker reports that the process may wait for ever, which is a false alarm if the real lock serves everyone in the end.
  Both kinds of fairness are assumptions about the world (`preferences-requirements-engineering`): write them down, check that the real system earns them, and give none to crashes.
- **"This change never happens"** is also listed under `PROPERTY`: `[][rec = "done" => rec' = "done"]_vars` says that no step takes the record away from "done".

Compare each formula with its sentence: name a run that the sentence forbids and check that the formula forbids it too, because a formula can be weaker than its sentence.
Write at least one promise that something happens in the end, because a design that does nothing keeps all the others.
Keep the checker's deadlock check on, and give the intended end of a run an explicit step that changes nothing; any other state without a next step is then reported.

## Choose small bounds and say them

Start with one request, two processes and one or two crashes.
Two crashes matter because a remedy must also survive a crash during its own recovery.
Then raise each bound by one, separately, as far as the run stays short, and see that the verdict stays the same.
Write the bounds at the top of the model and beside every result: "holds for two processes and two crashes", never "holds".
A random simulation, or a run that was stopped or hit a limit, has not tried every order; report it as such.

Set bounds with constants inside the steps, such as `crashes < MaxCrash`.
A state constraint (`CONSTRAINT`) or symmetry reduction (`SYMMETRY`) can make the result on a temporal property wrong, so use neither in a configuration that checks one.

## Read a counterexample and change the design

1. Retell the trace in the design's words, one sentence for each step, and find the first step after which the promise could no longer be kept.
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
2. **Each promise names the requirement it stands for.**
3. **The model names the source files it describes, and is run again when one of them changes.**
   Before there is code, it names the design document; add the files with the first commit of the code, and let the project's checks run the model whenever one of them changes.
   If the code now takes other steps, change the model in the same change.
4. **The model says at its top what it leaves out, what it assumes, and its bounds.**
5. **A pass never marks a promise as kept by the code.**
   Report it as "checked in the design only", in the words of `preferences-validation-assurance`.

[Omnigraph's models](https://github.com/ModernRelay/omnigraph/tree/68b7e7e8/verification/tla) show these rules at work: each configuration states the result it expects, a file lists the sources a model describes, and a script refuses a promise that has neither a planted fault nor a stated reason for having none.

## Tools

The commands and exit statuses below were tried with tlx 0.3.3 and with TLC from TLA+ tools 1.7.4.

Write the model in TLA+ and keep it to the standard modules, so that both checkers below read it.

- **While designing:** [tlx](https://github.com/tlaplus-x/tlx), which is fast, with `-tlc`, which makes its verdicts and state counts comparable with TLC's.
  Its README gives the ways to install it.
- **Before a result decides anything, and in the check that runs with the code:** Java TLC, the reference checker, from the [TLA+ tools](https://github.com/tlaplus/tlaplus) (`tlaplus` in nixpkgs, so `nix shell nixpkgs#tlaplus` gives the command `tlc`).
- **Only for a promise that must hold without bounds and is worth a proof:** [Veil](https://github.com/verse-lab/veil), which proves statements about protocols in Lean.
  It never reads the code either.

A search in tlx that takes longer than about 1.5 seconds may write generated C, compile it with `cc` where there is one, and run it from `~/.cache/tlx`, which by default may grow to 1 GiB; `TLX_CACHE` names another directory.

Give the project its own copy of the checkers, in its development shell and in its check, so that nobody depends on what happens to be installed.

**Read a model from outside before you run it, because a model is a program.**
One that uses `IOExec` or `IOEnvExec`, or their `Template` forms, starts any program with the rights of whoever runs the checker.
tlx has these operators built in (0.3.3), and Java TLC runs them when TLA+'s community modules are loaded.

```sh
tlx check -tlc -config guarded.cfg Pending.tla
(d=$(mktemp -d); trap 'rm -r "$d"' EXIT
 JAVA_TOOL_OPTIONS="-Djava.io.tmpdir=$d" tlc -metadir "$d" -config guarded.cfg Pending.tla)
```

Give every run of TLC its own directory for both settings, as above, because runs that share one overwrite each other's files, and some then end with status 1 or 150, which is a false alarm and no verdict.

Both exit with 0 when everything holds, 10 for a false `ASSUME`, which is a wrong constant or a wrong assumption in the model, 11 for a deadlock, 12 for a broken invariant and 13 for a broken property.
A deadlock is a finding about the design: a state from which nothing can go on; if that state is an intended end, give it its explicit step.
Any other status says nothing about the design; read the message.
A run stops at the first broken promise, and TLC 1.7.4 does not name a temporal property that failed, so a configuration that is meant to break a promise lists only that one.
When every promise holds, both must also report the same number of distinct states.
If they differ, the result decides nothing until you know why.

## Afterwards, in the code

- For every counterexample and every planted fault of order, write a test that forces that order in the real code: stop the process between the two steps and start it again, or hold one process after its reading until the other has finished.
  See the test fail on code that has the fault.
- Test the assumptions against the real thing, for instance that the receiver does ignore a repeated key; the model took them as given.
- Compare the code with its specification as `refinement-driven-development` describes; a checked model does not replace that.
- Leave behind the model, a configuration for each variant with its expected result, and one line in the design that names the promises checked, the bounds and what is left out.
