---
name: preferences-event-sourcing
description: Rules for storing state as events, covering refused commands, saving against a version, changing event types, snapshots, projections and their rebuild, tests of replay, and process managers. Load when implementing or reviewing event-sourced aggregates, projections, replay, sagas or CQRS.
---

# Event sourcing

Store events only where the history itself is needed, such as an audit, questions about the past, or a workflow whose steps must be recoverable; keep current state for the rest of the same system.
`preferences-distributed-systems` has the choice of authority, and `preferences-event-modeling` how the events are found.

## The Decider pattern

An aggregate is a Decider: `decide` answers a command with events or a refusal, `evolve` applies one event, and there is a starting state.
`preferences-domain-modeling`, Pattern 5, has the rules for the three.
Storing the events adds these:

- **`evolve` returns a new state** and does not change one in place, so prefer fmodel-rust to cqrs-es and esrs in Rust.
- **`evolve` names every event type and has no catch-all case**, so that a new type fails to compile until its effect on the state is decided.
- **What `decide` was given from outside is in the event**: the time, a new id, a random value, the price that was looked up.
  Replay reads it there and never asks for it again.
- **Each aggregate has a stream of its own.**

`preferences-theoretical-foundations`, `references/decide-evolve-lens.md`, has the algebra.

## Law 6: a refused command saves nothing

When `decide` refuses a command, it returns an error, and no event is saved.
Refusals are counted in metrics and logs, by aggregate type and reason, apart from failures of the infrastructure.

Record a refusal as an event only where the refusal itself is worth recording, as an event type of its own, with the reason for recording it stated beside that type.
A declined payment is an example: the order process reacts to `PaymentDeclined` by releasing the stock.
Applying such an event leaves the state unchanged.

**This is not the usual form of the law.**
In Kevin Hoffman's "Real World Event Sourcing", from which the number comes, a failure is recorded as an event.
Here it is not, because every replay, projection and consumer has to handle an event for as long as the log exists, and anyone who sends invalid commands could fill the stream.

## Saving

- **Append against the version the decision was made on**, read together with the events, not looked up while saving.
  On a conflict nothing is saved; load again and decide again, a limited number of times.
  When the answer to a saved command was lost, its retry conflicts with the command's own events: recognize it by the command's key, recorded with those events, and answer as before (`preferences-distributed-systems`, "Repeated messages").
- All events of one command are saved, or none.
- **fmodel-rust's handler for event-sourced aggregates does not make this check.**
  `preferences-rust-development`, `12-distributed-systems.md`, has a handler that does, and the append in SQL.
- The store must be able to refuse an append by version: an event database such as KurrentDB (formerly EventStoreDB), or a table with a unique `(stream_id, version)`.
  Kafka cannot, so use it to distribute events that such a store has saved.
- Many conflicts on one type of aggregate suggest that it is too large.

## Changing event types

- **A stored event is never changed, and neither is the meaning of its type.**
  A changed event is a new type beside the old one, for example `AccountCreated_v2`.
- **Do not add an optional field to an existing type.**
  Code then decides what its absence means, and when that code changes, the same events give another state.
- Convert old types to the newest on reading (upcasting), with a pure function that names the value it fills in; `refinement-driven-development`, "Stored data", says how it is checked.
- Where conversion on reading becomes too complex, write a new stream from the old one.
  The old stream remains the authority while the new one is built and checked.
  Then stop appends to it, copy the events that were added meanwhile, and move all writers together: while both accept appends, neither version check sees the other stream.
  Keep the old stream, unchanged.
- Personal data that may have to be erased does not go into an event in the clear.
  Keep it outside and refer to it, or encrypt it with a key per person that can be destroyed.

## Projections

- Everything in a projection comes from events: not from the clock, from another projection, or from a default the projector assumes.
- One projector writes a projection, and no other projector reads it.
- **Save the position in the same transaction as the change it stands for.**
  Where the read store cannot do that, record the event's id in the same write as its change, and let an event whose id is already recorded change nothing, whatever was written in between (`preferences-distributed-systems`, "Repeated messages").
  Keep the ids for as long as an event can be delivered again.
- **A position in a table of all events is not safe by itself.**
  In PostgreSQL, sequence numbers are given out before the commit, so a reader that has seen 5 may never see 4, which commits later.
  Store the transaction id (`xid8`) with each event, let the position be the pair of transaction id and sequence number, and read only below `pg_snapshot_xmin(pg_current_snapshot())`; or let one writer at a time append.
  That pair orders events across streams only.
  Within a stream its own version decides, because a transaction that took its id early can append late.
  Transaction ids do not survive a restore from a dump: assign new ones afterwards, and rebuild the projections.
- An event that a projector cannot handle stops that projection and raises an alert.
  To skip it is a decision, since what follows may depend on it; a skipped event is kept with its error.

**Rebuilding.**
Build the new projection beside the old one, compare them, switch the readers over, and only then delete the old one.
Replay goes to projectors alone: a notifier or process manager that receives old events sends the mails and commands again.
Watch the latency of live appends meanwhile, where both use the same storage.

## Laws for replay

Write `replay s es` for `foldl evolve s es`.

1. **Replay follows concatenation.**
   `replay s [] == s`, and `replay s (xs ++ ys) == replay (replay s xs) ys`, for every pure, total `evolve`.
   Combining states that were folded separately needs more: `replay mempty (xs ++ ys) == replay mempty xs <> replay mempty ys` holds when state is a monoid and `evolve s e == s <> convert e`.
   Continuing from a folded state is a case of the law of change (`preferences-workflow-orchestration-algebra`, `03-fp-discipline-and-enforcement.md`), and combining separately folded states one of the law of parts (`preferences-theoretical-foundations`, rules 3 and 4).
2. **A snapshot equals the replay of its prefix.**
   A snapshot at version `n`, once stored and loaded again, must equal `replay initialState (take n events)` under the `evolve` that will continue from it.
3. **Two streams may be merged in any order when their events commute.**
   For every event `a` of one stream and `b` of the other, `evolve (evolve s a) b == evolve (evolve s b) a` must hold in every state `s`.
   Each stream keeps its own order, so events of the same stream need not commute.
   A monoid is not enough for this: last-write-wins is associative, but the result depends on which write came last.

Splitting a list in memory and folding both parts passes for any pure `evolve`, so a test of the first law alone cannot fail.
Test it through the real storage format of the snapshot, which can lose or change a field:

```rust
proptest! {
    #[test]
    fn replay_from_a_stored_snapshot_equals_full_replay(
        events in prop::collection::vec(any::<OrderEvent>(), 0..50),
        cut in any::<prop::sample::Index>(),
    ) {
        let (before, after) = events.split_at(cut.index(events.len() + 1));
        let stored = encode_snapshot(&replay(initial_state(), before));
        let resumed = replay(decode_snapshot(&stored), after);
        prop_assert_eq!(resumed, replay(initial_state(), &events));
    }
}
```

`executable-specification-testing` has the design of the generator.

## Snapshots

- Add them when the measured time to load an aggregate calls for it, not from the start.
- A snapshot carries the version it was taken at; loading continues with the events after it, and the append expects the version of the last event read.
- Discard stored snapshots when `evolve` or the state type changes, because they hold the result of the old rules.
- A snapshot that cannot be written never fails the append.
- It replaces no events: they stay the authority, and none are deleted because a snapshot exists.

## Order across streams

Order is certain only within a stream.
Between streams, carry the id of the causing event in each event; clocks of different machines do not order them.

## Process managers

A process manager consumes events and issues commands, and has a state of its own for each process, such as one order.

- It remembers how far it has read, and its commands can be repeated safely, because it can receive an event twice (`preferences-distributed-systems`, "Repeated messages").
  Each command carries an id derived from the event that caused it and from its place among the commands of that event, so that three compensations for one failure have three ids.
- When a step fails permanently, it undoes the completed steps in reverse order.
  A step whose outcome is unknown, for example after a timeout, is settled first: ask, or repeat it with the same key.
- A compensation is a new event, such as `ReservationReleased`; the log keeps both.
- It performs no outside work itself.
  Code at the edge does that, and recognizes an event it has already handled by its key, whatever came in between.

### Choreography vs orchestration

Let the services react to each other's events where the flow is short and linear and each has a clear owner.
Use a process manager as coordinator where there is compensation, a condition, or a need to see where a process stands.

## What to measure

Beside the usual metrics (`preferences-observability-engineering`): time to load an aggregate by type, version conflicts, how far each projection lags behind and whether that exceeds what its readers accept, and the age of the oldest unprocessed event.
