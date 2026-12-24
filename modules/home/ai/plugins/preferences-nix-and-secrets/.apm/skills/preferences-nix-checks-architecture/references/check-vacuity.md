# Check vacuity: patterns and replacements

A vacuous check would pass under a plausible wrong implementation of its target, or sees only a failure that something cheaper already sees.
One question decides: would this check fail under a plausible wrong implementation that nothing else in the suite catches?
If so, keep it on the cheapest rung that still fails; if not, delete it.
Do not re-pin it to a new value, narrow it to another assertion that cannot fail, or keep it as documentation.

- [Self-comparison](#self-comparison)
- [Expected value computed by the code under test](#expected-value-computed-by-the-code-under-test)
- [Testing upstream software or the Nix language](#testing-upstream-software-or-the-nix-language)
- [The unreachable assertion](#the-unreachable-assertion)
- [The permissive scanner](#the-permissive-scanner)
- [Mechanism mismatch](#mechanism-mismatch)
- [Duplicate coverage across systems](#duplicate-coverage-across-systems)
- [Iterating over what was found](#iterating-over-what-was-found)
- [Negative controls](#negative-controls)

## Self-comparison

**Smell:** expected and actual value come from the same source, such as an option set to a literal and asserted to equal that literal.
Editing the literal moves both sides.

**Instead:** ask what the literal was to secure.
If it is a relation between independently defined values, such as a machine's inventory entry and its configuration, assert the relation in a module `assertions` entry or a nix-unit invariant.
If there is none, delete the check.

## Expected value computed by the code under test

**Smell:** the expected value comes from the function, module or helper that also produces the actual one, so a defect appears on both sides.

**Instead:** write expected values as literals for a few cases that tell right from plausibly wrong, or assert a property that does not use the implementation, such as a round trip (`executable-specification-testing`).

## Testing upstream software or the Nix language

**Smell:** the check fails only if nixpkgs, home-manager, clan-core or Nix itself is broken: that `lib.mkMerge` merges, or that a package has some `meta` attribute.

**Instead:** delete it.
Where the repository depends on an upstream behaviour, the check of its own behaviour covers it.
A check that guards a deliberate difference from upstream stays, because it tells you when the difference has gone.

## The unreachable assertion

**Smell:** a scanner looks for something that has no path into what it scans, such as a secret that no configuration is ever given.

**Instead:** trace the data.
If there is a path, scan that path and show with a known bad input that the scanner fails; if there is none, delete it.

## The permissive scanner

**Smell:** the scanner handles the inputs it understands and passes the rest, such as an encryption check that reads JSON and lets a plaintext YAML secret through.

**Instead:** fail closed.
An unknown format, a file that does not parse, an empty selection and a tool error all exit non-zero.
Feed it one input of each class it claims to reject, one it cannot parse among them.
For sops files that means: select every file of the secrets directories, parse `*.yaml` and `*.yml` as YAML and everything else as JSON, and fail on any that does not parse or when none is selected.

## Mechanism mismatch

**Smell:** a VM, a container or many subprocesses test pure logic, or a build tests a configuration value.

**Instead:** move it down the ladder in `SKILL.md`, "Operationalizing integrity".
A test of pure functions through 80 sequential subprocesses took minutes; the same cases in one process take seconds.

## Duplicate coverage across systems

**Smell:** the check exists on every system, and its derivation is the same on each.

**Instead:** gate it to one, after confirming that its inputs do not differ by system.
`SKILL.md`, "System gating", has both directions.

## Iterating over what was found

**Smell:** a clause judges the series, files or units it finds, not the set that the configuration declares, so it passes when a declared member emits nothing.

**Instead:** render the judged set from the evaluated configuration, such as the configured exporters or hosts, iterate over that, and fail on any member without an observation.

## Negative controls

Each property a check claims has a mutant that breaks exactly that property, and the check fails if a mutant passes.
A property that no mutant breaks may not be claimed.

Where a mutant runs:

- in the check's own derivation;
- in a mutant test beside a runtime test, when it needs a machine or container of its own, with its own size class;
- inline in the runtime test, when it is a variant of a query or program that the test already runs.
  It must run without error and give an answer other than the one the test requires, or the mutant's own answer where that is known.

### One mutant per property

One mutant shows that the check can fail for one reason; the other claims may still be unguarded.
A gate over recorded hashes, options and symbols has one for a changed file, a missing file, an unrecorded file, a changed option and a changed symbol, because each is a comparison of its own.
A judge with several refusal rules has one per rule, each the program without that rule.

### One difference, named in the failure

The mutant differs from the real input in one place, and the check asserts that the failure message names it.
A non-zero exit alone also accepts a missing tool or a malformed fixture as proof.
Where the mutant is a program without one rule, run it only on the case that rule decides, and assert that the case now comes out wrong; repeating every case multiplies the cost and adds nothing.
Bring a check that asserts only a non-zero exit to this rule when you next edit it.

### Mutants that stay reachable

A mutant made by replacing text becomes the original once a refactor removes that text.
Assert that the text still occurs in the source and that the mutant differs from the original.
When it no longer applies, rewrite it, or remove it together with the claim it supported.

### No import from derivation

Evaluation never reads a mutant back from the store (`preferences-nix-development`, "No import-from-derivation").
Build the mutated text at evaluation and pass it as a string: a source changed with `builtins.replaceStrings`, or a record changed with `lib.recursiveUpdate` and written with `builtins.toJSON`.
Otherwise mutate inside the build, with `sed` or a short script.

### Mutants within the size class

Mutants inside a check count against its size class.
Put the comparison into a small derivation that takes the built artifact as an input, so that all mutants share one build of it.
Where the mutated thing is itself a small program, rebuild only that program for each mutant.

### Properties that cannot be mutated cheaply

Some properties need real hardware, a remote service or a rebuild far beyond the size class.
Say so in a comment beside the check, name what covers the property instead, and keep it out of the check's name and description.
