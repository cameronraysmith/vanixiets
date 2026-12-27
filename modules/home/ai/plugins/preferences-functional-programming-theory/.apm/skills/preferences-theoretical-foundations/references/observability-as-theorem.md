# Verifying a read model

A read model is computed from the committed events and can be thrown away and rebuilt.
This page says what to check, depending on how it is computed; `preferences-event-sourcing` has the operation of projections.

## Which law applies

| How it is computed | What must hold |
|---|---|
| Always from the first event to the last, by one projector | It is a pure function of the events: the same events give the same model |
| Step by step, continuing from a stored position | The stored model plus the new events equals a full recomputation |
| In parts that are merged: shards, days, parallel workers | `project (xs ++ ys) == project xs <> project ys`, and `project [] == mempty` |
| In parts that arrive in any order | The same, and `<>` is commutative |
| In parts that may arrive twice | The same, and `<>` is idempotent, or repeated parts are recognized and dropped |

The second line is the law of change for a read model (L7, stated in `preferences-workflow-orchestration-algebra`, `03-fp-discipline-and-enforcement.md`), and the third is Rule 3 of [`../SKILL.md`](../SKILL.md#the-rules).
That third line says that `project` is a monoid homomorphism from lists of events.
Every projection of the form "observe each event, then combine" has this property as soon as `<>` is associative with a unit; nothing else is used in the proof, and commutativity is a separate question.
[worked-example/Limit.lean](worked-example/Limit.lean) proves it as `fmap_hom` and `project_hom`.
No line of the table covers events that are changed or removed afterwards; the page named for the law of change says what an update then needs.

## Choosing what is merged

- Count in integers, fixed-point decimals (a fixed number of places, not rounded while adding) or rationals.
  Python's `Decimal` rounds every sum to its context, 28 digits by default, so it is not exact by itself.
  Floating-point addition is not associative, so two shardings of the same events can give different sums.
  Where floats have to be used, compare within a stated tolerance and say that the model is approximate.
  Or always add them in one fixed order and grouping, whatever the shards; the result is then reproducible, though still rounded.
- An average is not mergeable; the pair of sum and count is.
  The same goes for percentiles (merge histograms with fixed buckets) and distinct counts (merge sets, or a sketch with its stated error).
- "Last value wins" is associative and not commutative: across shards it needs a timestamp or a version, with a rule for ties.

## The test

Compare two computations that can really differ.
Splitting a list in memory and folding both halves with the same function tests little, because it cannot fail for an exact monoid.

- Run the real path, with its stored state, its SQL and its number types, over generated events with several splits, and compare with a full recomputation.
- Include the empty log, one event, a split at each end, and, where the order is not fixed, a permutation.
- In production, recompute one part from the events at intervals and raise an alert when it differs.

A model that lags is a correct model of a shorter log, not a wrong one, so show its position beside it.
It can therefore answer a question and must not decide whether a command is allowed.

## Compaction, caches and views

- **A log may be compacted for a read model**, by dropping or joining events, exactly when every continuation still gives the same model.
  Another read model, an audit or a new projection may need what was dropped, so compact a copy and keep the log.
- **A cached answer stays valid across an event** when the query gives the same result before and after it.
  Where that cannot be decided for an event, drop the entry; an expiry time only limits how long a wrong answer is shown.
- Views lose information: events cannot be recovered from a view, which is why the log is the authority.

## Snapshots as a cofree structure

This reading is ours and not established doctrine; it holds for one linear log, where the event functor is `F X = 1 + E × X`, with `1` for the end of the log, and not for a log that branches.
Annotate each position of the log with the state folded up to there, and the result has the shape of `Cofree F State`.
`extract` is then the snapshot at a position, and `duplicate` puts at every position the snapshot together with the events that follow it, which are all the points from which a replay can resume.
It gives the suffixes of the log, not its prefixes; the prefixes are already folded into the annotations.
What it asks of the code is the second line of the table above: resuming at any position gives the same state as a full replay.
