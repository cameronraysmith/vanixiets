# Pinned external boundaries and their revalidation

Some derivations patch or extend an upstream they cannot test in an ordinary build.
A patched out-of-tree kernel module is the common case: made for one kernel, it can compile cleanly against another and still misbehave, because the code around the patch, a header or an option has changed.
Such a derivation must fail loudly when the part of the upstream it depends on moves, so that a person judges the change before it reaches a system.

## What to record

Do not pin the upstream's version or the hash of each patched file: that asks the question at every release, including the many that change nothing relevant.
Record beside the derivation, as committed data:

- the hash of each upstream file the build compiles or includes within the recorded directories, taken from the build's own dependency output (for a kernel module, kbuild's `.cmd` files), not from a hand-written list;
- the hash of each upstream file it depends on without compiling it, such as a source it copies routines from or the makefile that selects its objects;
- the value of each configuration option those files test, plus the options that select the module and those that govern its interface, such as module signing and symbol versioning;
- each symbol it imports, with what the upstream records about it (for a kernel module, export type and namespace).

## The gate

A gate derivation computes the same record from the upstream source and the derivation's own build, and compares the two.

- It fails naming every entry that differs, a newly included file among them, and names the document that describes revalidation.
- Where the derivation compiles from the unpatched upstream source while the upstream's own build applies patches, it also fails, naming patch and file, when one of those patches touches a directory the derivation compiles from.
- It compares inside a build, never at evaluation, so a moved upstream fails only a build and no import-from-derivation is needed.
- Whatever installs the derivation depends on the passing gate, so it reaches no system unchecked.
- Mutants, each changing one recorded entry or one input, must make it fail naming that entry (`preferences-nix-checks-architecture`, `references/check-vacuity.md`).

## When it fails

A person reads each named change in the upstream and decides whether the derivation still holds: whether the patch target moved, a copied routine diverged from its original, an option it depends on changed, or an imported function's contract changed.

- If it holds, re-record from the build's own manifest, never by editing values until the build passes, and commit the record with the change that moved the upstream.
- If it does not, fix the derivation or its patch first, then re-record.
- A build that fails before the gate can compare, such as a patch that no longer applies, calls for the same reading.

Re-recording without reading turns the gate into a check that cannot fail.

## What it cannot see

The gate sees recorded text, option values and symbols.
It misses upstream code that the derivation calls but neither compiles nor includes, a header from outside the recorded directories, and behaviour selected by an unrecorded option.
Checks on the running system after deployment are what catches those, so they stay part of every upgrade.
