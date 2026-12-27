# Event-sourced commands, sagas and the outbox in Rust

`preferences-event-sourcing` has the pattern and `preferences-distributed-systems` the choice of authority and the rules for repeated messages; this page holds what is particular to Rust and what goes wrong in practice.

## Deciders with fmodel-rust

Prefer fmodel-rust to cqrs-es and esrs: its `evolve` returns a new state instead of changing one, and `combine` joins two deciders into one.

- The state is `Option<T>`, with `None` for an aggregate that does not exist.
- A refused command is an `Err` with a typed reason and saves nothing; there is no event such as `OrderNotCreated`.
  A refusal is an event only where it is worth recording for itself, such as a payment the provider declined; state the reason beside that event type, and let `evolve` keep the state.
- `decide` does no I/O, so its error type has no infrastructure errors.
- `combine` needs the same error type on both sides, so call `map_error` first.
  `map_command` takes one function, from the outer command to the inner; `map_event` takes one for each direction.
- In `DeciderTestSpecification`, `given` (events) goes with `then` and `then_error`, and `given_state` with `then_state`.
  `then` ignores a given state without a warning.

## Save against the version you decided on

fmodel-rust's `EventSourcedAggregate::handle` drops the versions it fetched, and the repository's `save` receives only the events (0.9.1).
Two commands at once can then both read the same history, both be allowed and both be saved, although the first should have made the second impossible.
A store that looks up the newest event while saving does not prevent this: it finds the other command's event and links to it without a conflict.
The library's `StateStoredAggregate` does pass the version to its save.

Use the library's deciders with a handler of your own:

```rust
use fmodel_rust::decider::{Decider, EventComputation};
use std::future::Future;

const ATTEMPTS: u32 = 5;

pub trait EventLog<C, E> {
    type Error;

    /// The stream's events in order, and the version of the last one, 0 for an empty stream.
    fn read(&self, command: &C) -> impl Future<Output = Result<(Vec<E>, u64), Self::Error>> + Send;

    /// Saves all events or none, and only while the stream's last version is `expected`.
    /// `Ok(false)` means that the stream has moved on and nothing was saved.
    fn append(
        &self,
        command: &C,
        expected: u64,
        events: &[E],
    ) -> impl Future<Output = Result<bool, Self::Error>> + Send;
}

#[derive(Debug, PartialEq)]
pub enum HandleError<R, L> {
    Refused(R),
    Log(L),
    Contended,
}

pub async fn handle<C, S, E, R, L: EventLog<C, E>>(
    decider: &Decider<'_, C, S, E, R>,
    log: &L,
    command: &C,
) -> Result<Vec<E>, HandleError<R, L::Error>> {
    for _ in 0..ATTEMPTS {
        let (history, expected) = log.read(command).await.map_err(HandleError::Log)?;
        let events = decider
            .compute_new_events(&history, command)
            .map_err(HandleError::Refused)?;
        if log
            .append(command, expected, &events)
            .await
            .map_err(HandleError::Log)?
        {
            return Ok(events);
        }
    }
    Err(HandleError::Contended)
}
```

A conflict decides again on the new history; it never saves the old decision again.
An `append` that fails with a lost connection may still have been saved.
So that a caller can repeat a command without applying it twice, give each command a key and insert one row for it, under a unique constraint of its own, in the transaction that saves its events.
The row holds the caller, the operation, the key, a hash of the command and the stored result (`preferences-distributed-systems`, "The receiver's side").
The key does not go under a unique constraint on the event rows, where the second event of the same command would violate it.
Look the key up in every round of the loop, before deciding: answer a known one with its stored result, and refuse it when the hash differs.
The look-up only saves work and gives the right answer; the constraint is what protects.
A violation of this constraint means "already done", one of `UNIQUE (stream_id, version)` means "decide again"; tell them apart by the constraint's name, or a repeated command ends as `Contended` although it succeeded.

Test the handler with two overlapping commands of which only one may succeed.
A test that runs commands one after another, or on a single database connection, cannot show the fault.

### The append in SQL

The table has `UNIQUE (stream_id, version)`, and all events of a command are inserted in one transaction, numbered from `expected + 1`:

```sql
INSERT INTO events (stream_id, version, event_type, payload)
SELECT $1, $2, $3, $4
WHERE NOT EXISTS (SELECT 1 FROM events WHERE stream_id = $1 AND version >= $2);
```

A conflict arrives in two forms, and both mean "roll back and decide again":

- No row is inserted, because the other command had already committed.
  That is no error in SQL, so the code checks after each statement that `rows_affected()` is 1, and rolls back at the first where it is not.
  The code does so because, when the command has a second event, its own statement can still succeed and would save half a decision.
- The unique constraint is violated, because the two transactions overlapped.

## Reactions and sagas

- **A reaction that must not be lost starts from the stored events**, in a process manager that remembers how far it has come (`preferences-event-sourcing`).
  A loop in memory that turns saved events into the next commands loses the rest when the process stops.
- When such a loop retries, it retries the one command that met a conflict; running the whole chain again repeats commands that are already saved.
- fmodel-rust's `EventSourcedOrchestratingAggregate` computes the events of the whole chain and hands them to one `save`, but the versions it fetched do not reach that save either.
- **Retry a step that failed for a passing reason only if repeating it is harmless**: after a timeout it may already have happened.
- When a step's failure is final, undo every completed step in reverse order.
  A step whose outcome is unknown is settled first: ask, or repeat it with the same key, since a refund can otherwise arrive before the late charge.
  This holds for a validation error as well, once any step has completed.
- A compensation can fail as well.
  Repeat it, and report it when it keeps failing; never discard its error.
- The saga's transitions are a function without I/O from an event to commands, tested with chosen and with generated sequences of events.
  A finished saga issues no command.

## Outbox and repeated requests

- Write the message in the transaction that changes the state, and mark it as sent after publishing it.
  It can be published twice, so consumers must tolerate repeats.
- Find open messages by their mark, not by remembering the last `created_at` or id that was read: a transaction that began earlier can commit later, and its message would be skipped.
- Give each message its stream and its number in that stream, and publish a stream's messages in that order.
- Commit the mark for each message or small batch; when one transaction covers a hundred, a failure at the last publishes the other ninety-nine again.
- In PostgreSQL, `FOR UPDATE SKIP LOCKED` lets several publishers share the table, but then messages of one stream can overtake each other.
  Where their order matters, one publisher serves a stream.
  SQLite has no such clause.
- An idempotency key is claimed under a unique constraint in the transaction that has the effect.
  Middleware that looks up a stored response, runs the handler and stores the response afterwards lets two simultaneous requests both run.
