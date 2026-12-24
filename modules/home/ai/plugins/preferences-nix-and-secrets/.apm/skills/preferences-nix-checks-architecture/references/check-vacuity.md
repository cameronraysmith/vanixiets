# Check vacuity: patterns and replacements

This reference supports "Operationalizing integrity" in the parent skill.
A vacuous check is one that would pass under a plausible incorrect implementation of its target, or one whose failure mode is already observed more cheaply elsewhere.
An audit of about 80 checks in one repository found about 60 in one of the patterns below.
Each pattern subsection gives the smell a reviewer can recognize, an instance (from that audit where it says so), and the replacement; "Negative controls" at the end gives how a check proves it can fail.
The patterns are not exclusive; a single check often exhibits two.

## Self-comparison

The smell is a check whose expected value and actual value are read from the same source.
The common form sets an option to a literal in a module and then asserts that the evaluated option equals the same literal, or reads a value back from the option that set it and compares it with itself.
The module system already guarantees that an option holds the value it was set to, so the check can fail only if the module system is broken.

The audit found structural checks that read a value back from the option that set it and compared it with the literal used to set it.
None of them could fail under an edit to the code they appeared to protect, because editing the literal moved both sides together.

The replacement is to ask what property the literal was meant to secure.
If it is a relation between independently defined values, such as a machine's inventory entry and its configuration, assert the relation as a module `assertions` entry or a nix-unit relational invariant, as in "Relational invariants via nix-unit" in the parent skill.
If there is no such relation, there is nothing to check and the check is deleted.

## Expected value computed by the code under test

The smell is an expected value produced by calling the same function, module, or library path that produces the actual value.
The check then verifies that the code agrees with itself, which it always does.
A milder form computes the expected value with a re-implementation that shares the same helper, so a bug in the helper appears on both sides.

The audit found checks whose expected values were computed by the code under test, so a defect in that code would have produced a matching defect in the expectation and the check would still have passed.

The replacement states expected values independently: as literals for a small number of cases chosen to distinguish correct from plausible incorrect behaviour, or as a property that does not depend on the implementation, such as a round trip or an invariant over all inputs.
`executable-specification-testing` covers the property form.

## Testing upstream software or the Nix language

The smell is a check that would fail only if nixpkgs, home-manager, nix-darwin, clan-core, or Nix itself were broken.
Asserting that `lib.mkMerge` merges, that a nixpkgs package has a given `meta` attribute, that `builtins.toJSON` emits JSON, or that an upstream module produces the systemd unit it documents are all of this kind.

The audit found checks asserting facts about upstream packages and about Nix evaluation semantics, which the repository's code neither implements nor can fix.
Upstream maintains its own test suites, and an upstream regression that matters to the repository surfaces when its own configuration or behaviour checks fail on the new lock.

The replacement is deletion.
Where the repository genuinely depends on an upstream behaviour, the check that covers it is the check of the repository's own behaviour that relies on it, which fails for the right reason and names the repository's artifact.
A check that guards a deliberate divergence from upstream is not of this kind: a check asserting that clan's mesh controller package still differs from the one nixpkgs ships stays, because it is obsolete the moment the two match.

## The unreachable assertion

The smell is a scanner or assertion whose target material can never reach the thing being scanned.
It looks like protection and cannot fail, because the input it guards against has no path into the configuration.

The audit found a disclosure audit that scanned generated configuration for a value that was never fed into any configuration in the first place.
No edit to the configuration code could make that value appear, so the check had no failure mode under any plausible change.

The replacement starts by tracing the data flow.
If there is a real path by which sensitive material could enter the output, the scanner targets that path and is tested by feeding it a known-bad input to confirm it fails.
If there is no path, the check is deleted; a guard against an impossible event is not defence in depth, it is noise that dilutes the signal of the checks that can fail.

## The permissive scanner

The smell is a scanner that classifies its input, handles the classes it understands, and lets everything else through.
The failure mode is silent: the scanner reports success on exactly the inputs it was never designed to examine.

A secrets encryption-integrity check validated sops metadata on JSON files and passed any file that was not JSON.
A plaintext YAML secret was therefore a passing input to the check whose purpose was to reject plaintext secrets.
The corrected check selects every regular file in the encrypted-secrets directory and every `secret` file in the generated-vars directory, parses each according to the sops extension rule (`*.yaml` and `*.yml` as YAML, everything else as JSON), and reports any file it cannot parse as "not parseable in its sops format", which is a failure.
It also fails when it selects no files at all, because an empty selection is indistinguishable from a broken selector.

The rule is that a scanner must fail closed: anything it does not understand is a failure, not a pass.
A new file format, an unparseable file, an empty input set, or a tool error must all produce a non-zero exit.
Confirm the property by feeding the scanner one input of each class it claims to reject, including a class it does not parse.

## Mechanism mismatch

The smell is a heavy mechanism used to test something a lighter one observes equally well: a VM, container, or many subprocesses to test pure logic, or a build-time derivation to test a configuration value.
The cost is paid on every run and buys no failure mode that the lighter mechanism lacks.

The audit found a credential test that spawned about 80 sequential subprocesses and took 3 minutes 55 seconds, exercising functions whose logic was pure.
An in-process unit test of the same pure functions covers the same cases in seconds.

The replacement is to move the check down the placement ladder in "Operationalizing integrity": configuration facts to module `assertions` or fleet obligations judged in the machine checks, pure logic to in-process unit tests, and only executed behaviour to build-time derivations.
The escalation rules in "Choosing among integration regulators" in the parent skill are the same principle applied within the integration category.

## Duplicate coverage across systems

The smell is a check exposed on every system whose derivation does not depend on the system.
Each additional system re-evaluates and, if uncached, re-builds an identical computation and adds no evidence.

The audit found checks whose derivations were identical on every system yet were exposed on all of them, so the same evidence was evaluated once per system.

The replacement is to gate the check to one system with `lib.optionalAttrs (system == "x86_64-linux")`, after confirming that its inputs do not differ by system.
The opposite error is not a fix: a check whose derivation genuinely differs per platform, such as a package, a dev shell, or a platform-gated module branch, stays on every system it can fail on.
"System gating" in the parent skill states both directions.

## Iterating over what was found

The smell is a regulator clause that judges whatever series, files, or units it happens to find, rather than the set the configuration declares.
When a declared member emits nothing, the clause has nothing to iterate over and passes, so the absence it should report is the condition under which it goes quiet.
A telemetry regulator's exporter queue-size clause passed when no queue-size series existed, because it judged only the series it found.

The replacement renders the judged set from the evaluated configuration, such as the configured exporters, targets, or hosts, and has the clause iterate over that set, failing on any member with no observation.
This is the permissive scanner's fail-closed rule applied to a declared set: an empty or partial observation is a failure, not a pass.

## The single test

Every pattern above is an instance of one question, the severity criterion from `preferences-validation-assurance` applied to the check itself.
Would this check fail under a plausible incorrect implementation of its target that nothing else in the suite catches?

If the answer is yes, the check stays, on the cheapest rung that preserves that failure.
If the answer is no, the check is deleted.
It is not re-pinned to a new expected value, re-scoped to a narrower assertion that is still unfalsifiable, or kept as documentation; each of those preserves the cost and the false signal of coverage while adding no failure mode.

## Negative controls

The patterns above find a vacuous check after it exists; a negative control keeps one from being written.
Each property a check claims has a mutant that breaks exactly that property, and every mutant runs in the check's own derivation, in a mutant test declared beside a runtime test through the repository's mutant helper, or, where the mutant is a variant of a query or program a runtime test already runs, inline in that test; the check fails if any mutant passes.
The inline form fits a mutant that needs no machine or container of its own, such as a rendered query or a program variant run against the fixture the test already holds, and it asserts that the mutant runs without error and that its answer differs from the exact answer the test requires of the unmutated query or program on that fixture; where the mutant's own answer is known, it asserts that answer instead.
The rules below say how to build those mutants so that each one proves what it is meant to.

### One mutant per property

A single mutant shows that the check can fail for one reason; every other property it claims may still be unguarded.
A gate that compares a record of file hashes, option values and imported symbols has separate mutants for a changed file, a file that disappeared, a file the record lacks, a changed option, a changed export type, a changed namespace, and an imported symbol that is no longer exported, because each is a separate comparison that can break on its own.
A judge with several refusal rules has one mutant per rule, each the program with that rule removed.

### One difference, named in the failure

The mutant differs from the real input in one place, and the check asserts that the failure message names that item: the recorded entry, the rule, or the case.
A check that fails for another reason, such as a missing tool, a malformed fixture or an unrelated case, proves nothing about the property, and asserting only a non-zero exit accepts those failures as evidence.
Where the mutant is a program with one rule removed, run it on the case that rule decides and assert that the case now comes out wrong; that also holds the mutant to the one case it must fail, as "Operationalizing integrity" in the parent skill requires.
A check that asserts only a non-zero exit is brought to this rule when it is next edited.

### Mutants that stay reachable

A mutant made by replacing text in a program's source becomes the unmodified program once a refactor removes that text, and a mutated fixture field stops mattering once the check stops reading it.
Assert that the text a mutant replaces still occurs in the source and that the mutant differs from the original, so a stale mutant stops the check with a message that says so.
When a refactor makes a mutant unreachable, rewrite it against the new code or remove it together with the claim it supported; never leave it in place, passing vacuously or failing for a reason unrelated to its property.

### No import from derivation

Evaluation never reads a mutant back from the store.
Construct the mutated text at evaluation and pass it to the derivation as a string: a source read from the repository and changed with `builtins.replaceStrings`, or a record changed with `lib.recursiveUpdate` and serialized with `builtins.toJSON`.
Otherwise perform the mutation inside the build, with `sed` or a short script over the source.
A mutant that one derivation writes to the store and evaluation then reads is import from derivation, and evaluators that forbid it fail to evaluate the check at all; "No import-from-derivation" in `preferences-nix-development` states that rule.

### Mutants within the size class

Mutants that run inside the check count against the check's size class.
A runtime test's mutants that need a virtual machine or container of their own are separate tests, each with its own size class, because one run per mutant cannot fit inside the parent test's limit; mutants that run inline in the parent count against the parent's class.
The comparison should be factored into a small derivation that takes the built artifact as an input, so that the real comparison and every mutant share one build of the artifact and only the comparison runs again per mutant; a check small enough that a rebuild per mutant still fits its class may rebuild instead.
A mutant that rebuilds the artifact multiplies the check's cost by the number of mutants.
Where the mutated thing is itself a small program, rebuild only that program per mutant, not the fixtures or systems around it.

### Properties that cannot be mutated cheaply

Some properties have no mutant in proportion to the check: one that needs real hardware, a remote service, or a rebuild far beyond the check's size class.
Say so in a comment beside the check, name the check or procedure that covers the property instead, and keep the property out of the check's name and description.
