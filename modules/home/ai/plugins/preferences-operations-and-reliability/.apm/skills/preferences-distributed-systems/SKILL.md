---
name: preferences-distributed-systems
description: Who has authority over data that several services hold, how a change and its message stay together, and how repeated messages and requests are made harmless with idempotency keys. Load when services exchange events or commands, when a call to another service may be retried, or when data is copied between systems.
---

# Authority and repeated messages

## Who has authority

For each piece of data, one place is the authority.
Every other copy is derived from it, is written by nothing else, and can be built again from it.
Name the authority in the design before choosing any technology.

| Authority | Choose it when | Its price |
|---|---|---|
| **The service's database**, with events as notifications. The default | Current state is what matters | History has to be added; state and message must be saved together (next section) |
| **Event log as authority** | The history itself is required: an audit, questions about the past | Reads go through projections that lag behind, and old event types stay readable forever |
| **The run's log as authority**, with the state for operation derived from it | Long-running work that must resume after a crash | Log and state must be written atomically; prefer an existing engine for durable workflows (which one, and how ready it is: `preferred-stack`) |

With the event log as authority, a command is decided on state rebuilt from the log, never on a projection, and appended against the version it was decided on (`preferences-event-sourcing`).

## A change and its message

Never write the state and then publish, or publish and then write: a crash between the two makes the systems disagree, and nothing notices.

- **Transactional outbox, the default:** the message is a row in the same transaction as the change, and a separate process publishes it and marks it as sent.
- **Event log only**, where the log is the authority anyway: consumers read the log.
- **Change data capture** only for an existing system whose code cannot be changed; it yields changed rows, which still have to be translated into events.

An outbox publishes at least once, so its consumers must tolerate repeats.
`preferences-rust-development`, `12-distributed-systems.md`, has its traps: finding open messages, the order between several publishers, and the size of a batch.

## Repeated messages

A sender that got no answer cannot know whether the work was done.
So every operation with an effect that another service or a queue can trigger is made safe to repeat.
Safe means the law of retry (L9 in `refinement-driven-development`, `references/the-laws.md`): a message whose key has already been accepted changes nothing, whatever was written between the two deliveries.
The usual wording, "doing it twice is the same as doing it once" (`e · e = e`), is too weak, because it covers only a repetition that follows at once.
There are three ways to get there.

**By nature.**
Where nothing else writes the value, setting it, or an insert under a key the sender chose, gives the same result twice.
Where another write can come between, that is not enough: a late repetition of "set to A" undoes a later "set to B", so such a write carries a version.

**By a precondition.**
`UPDATE orders SET status = 'SHIPPED' WHERE id = $1 AND status = 'PENDING'` applies once, as long as nothing sets the status back to `PENDING`.
When it changes no row, read the row before answering: "already shipped" is a success, "cancelled" is a refusal.

**By an idempotency key**, for everything else.

### The sender's side

- **The key belongs to the intended effect, not to the attempt.**
  Derive it from what is being done, such as the booking and the step, or create it once and save it before the first call.
  A key made anew for each attempt protects nothing.
- A new intention, such as a second payment for the same order that is really wanted, gets a new key.
- Each retry sends the same key with the same content.
- A service that calls another in turn passes on a key derived from the one it received.
- The key contains no personal data.

### The receiver's side

The key is claimed under a unique constraint, in the transaction that has the effect:

```sql
BEGIN;  -- READ COMMITTED
INSERT INTO processed_requests (caller, operation, key, request_hash)
VALUES ($1, $2, $3, $4)
ON CONFLICT DO NOTHING;
-- One row inserted: do the work here and store its result in the row.
-- No row inserted: change nothing, and read the row that is there.
--   Same request_hash: answer with its stored result.  Another: refuse the request.
COMMIT;
```

- `caller`, `operation` and `key` are `NOT NULL`, because two rows with a `NULL` there do not conflict.
- In PostgreSQL, an overlapping request with the same key waits at the `INSERT` until the first one commits or rolls back.
  Looking the key up first and storing it afterwards lets both run.
- The key counts for one caller and one operation, so that nobody receives another caller's result.
- Store results that are final, refusals included.
  A passing failure rolls back together with the key, so that the retry can succeed.
- **Keep keys longer than the longest possible repetition**, including a message redelivered by hand from a dead letter queue.
  Twenty-four hours is a common choice for calls that a client retries, and too short for a queue that holds messages for days.
- A consumer of messages does the same with the message's id: one transaction for the id and the effect.

### When the effect is outside the database

A payment or an email is not covered by the transaction.

1. Commit the intention with its key, in the state "in progress", with who works on it and until when.
2. Make the call, with the key.
3. Commit the result.

The commit in step 1 ends the wait of an overlapping request, so the state has to do what the lock did.
A request that finds "in progress" answers just that; it neither calls nor asks the provider.
Only the owner goes on with the work.
Another process may take it over only after the time has run out, by an update on the condition that owner and time are still the ones it read.
That time is longer than the call can last, its timeout included.

After a crash or a timeout between 1 and 3, the outcome is unknown to whoever holds the work.
Repeat the call with the same key, if the provider honours keys and still remembers this one; Stripe's first API version, for example, may forget a key after 24 hours and then treats the call as new.
Otherwise ask the provider whether the effect exists before repeating.
Where it can do neither, decide for each effect whether a missing one or a double one is worse, and leave a payment to a person.

### The test

Deliver a message, make another write to the same record, and deliver the same message again: the state must equal the one after the first delivery and the other write alone.
Then, where the effect and the record of the key are two writes, as with an effect outside the database, stop the handler between them and deliver again: the outcome must be the one chosen for that case above.
To generate many such sequences of deliveries and writes, use the stateful property tests in `executable-specification-testing`.

## Undoing across services

- Before building the flow, write down for each step how it is undone; what cannot be undone, such as an email or a shipment, comes as late as possible.
- A compensation is itself repeated until it succeeds, so it needs a key too, and an alert when it keeps failing.
- `preferences-event-sourcing` has process managers and the choice between choreography and orchestration.

## Order and time

- Do not decide which write is newer by the clocks of different machines; compare versions that the authority gives out.
- "The last write wins" discards the other write without a trace; use it only where that loss is acceptable.
- A stale read is acceptable only where the design says how stale, and no decision that must hold is made on it.

## What to measure

The age of the oldest unsent outbox row, the depth and age of the dead letter queue, repeated keys by caller, and requests that reuse a key with other content, which are faults of the caller.
Record retries as events on the span of the call, not as spans of their own.
