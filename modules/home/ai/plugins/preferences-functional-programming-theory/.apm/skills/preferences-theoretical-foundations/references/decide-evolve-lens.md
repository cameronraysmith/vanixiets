# Decide, evolve, and the shape of components

`preferences-domain-modeling`, Pattern 5, has the rules for a Decider, and `preferences-event-sourcing` says how its events are saved and replayed.
This page says how to find one in existing code, what follows from its shape, and when two may be combined.

## Making decide and evolve explicit

A component that changes state in a method usually mixes three things.
Record commands and results of the old code first, and compare after each step:

1. **Name what happened.** For each place where state is assigned, write the event that the assignment records.
2. **Move the assignments into `evolve`.** It takes the old state and one event and returns the new state, without a condition that refuses anything.
3. **Move the conditions into `decide`.** It returns the events, or the reason for refusing, and changes nothing.
4. **Pass in what comes from outside**: time, ids, random values, prices.
   What `evolve` needs of them goes into the event.
5. **Leave I/O to the caller**, which loads, decides, and saves only if the version it loaded is still the newest.

A Decider does not require that events be stored.

## What follows from the shape

- **State is a fold.** `currentState = foldl evolve initial events`, oldest event first.
  Any other way of keeping the state, such as a cached value or a table that is updated step by step, equals this fold exactly when two things hold: it starts at `initial`, and appending `e` changes it as `evolve` does.
  Those two conditions are the test for a hand-written incremental version.
  They are the law of change for this fold (L7, stated in `preferences-workflow-orchestration-algebra`, `03-fp-discipline-and-enforcement.md`); where the store computes the update, as in SQL, the law of operations applies to it too (L5, stated in `refinement-driven-development`, "Stored data").
- **The structure is in `evolve`.** With the initial state it is an algebra for `F X = 1 + X × Event`, whose initial algebra is the list that grows at its end, and the fold is the unique map out of it.
  On a list built from the front, the same construction is a right fold and would apply the newest event first.
- **`decide` reads.** It gives, for a state, the answer to every command.
  So the whole is a Moore machine whose input is an event and whose output is a function from commands to events or a refusal.
  Two states that answer all commands alike, now and after any further events, need not be distinguished: this is what allows the representation of the state to change without migrating events.
- A Moore machine can be written as a lens in the sense of categorical systems theory, a map from states to outputs together with an update.
  That is a statement about its two functions; the get and put laws of a field accessor do not hold and are not meant.

## Combining two Deciders

Two Deciders with the same type of refusal combine into one: a command or event is one or the other, and the state is the pair.
Each event changes only its own half, and the combined Decider is terminal when both halves are.

- The unit has no commands and no events, one state, and counts as terminal.
  With a unit that is never terminal, combining would change the meaning of `isTerminal`.
- Combining is associative up to the nesting of the pairs, so any number can be combined in any grouping.

**Saved as one stream, the pair is one consistency boundary**: a command to one half conflicts with a simultaneous command to the other.
Combine to run or test two components together, or where a rule spans both; otherwise keep two streams.

## State as a monoid

Where every field has an associative `<>` with a unit, and an event's effect does not depend on the current state, `evolve s e = s <> effect e`.
States folded separately, each from the unit, can then be merged, and a new kind of event is one line.

- Do not force it: a rule across fields, or an update that looks at the old value, needs an ordinary `evolve`.
- Check what `<>` means for each field.
  Haskell's `Map` keeps the left value on a common key and does not add the two, so quantities need a map that combines its values.
- **A commutative monoid is not yet a CRDT.**
  Replicas that exchange whole states may merge the same state twice, so the merge also has to be idempotent, as a maximum or a union is and a sum is not.
  With a sum, each contribution must be applied exactly once.
