# The observable-outcome discipline

This file is the one home of these examples; other skills state the rule and point here.
The rule and its two questions, independent oracle and public surface, are in [`SKILL.md`](../SKILL.md).

The assertions come from the pytest-bdd steps of a small Python package, `ledger`.
`decide(command, state)` returns `Ok` with the emitted events or `Error` with a domain reason, and a state such as `Active(100)` is rebuilt by folding the event history.
`balance_of(store, stream)` is the public projection that reads a balance from an `EventStore`; `_STREAM` and `_INSTANT` are the account's stream name and the instant of the test clock.

## Assertions that can fail

```python
assert decision == Ok([Deposited(50)])       # the emitted event, written by hand
assert decision == Error(Overdraft())        # names which rule fired, not only that something failed
assert reconstructed == Active(60)           # 60 worked out from the story: 100 in, 40 out
assert balance_of(store, _STREAM) == 60      # a literal, read through the public projection
```

One is weaker than it looks:

```python
assert math.isclose(area_value, math.pi * radius**2)
```

It repeats the formula of the production path, so it catches a wrong radius but not a wrong formula.
Prefer a literal area, and use the formula only when no literal is practical.

## Assertions that are green and prove nothing

**The value compared with its own constructor.**

```python
# effect = grade_of(handle).effect
assert effect == EffectGrade.of(EffectAtom.Read, EffectAtom.Append)
```

`@graded` stored exactly this value on `handle`, and nothing enforces it at runtime, so the assertion is `x == x`.
Make it a property or law test (`executable-specification-testing`), or enforce the grade so that a violation becomes observable.

**Private state behind a protocol.**

```python
envelopes = store.streams[_STREAM]
assert [envelope.occurred_at for envelope in envelopes] == [_INSTANT]
```

This ties the scenario to the storage layout, and stays green when the public read breaks.
Read the instant through whatever the store exposes.

**An import check in the form of a scenario.**

```python
try:
    import icontract_hypothesis
except AttributeError:
    return None
```

The When swallows the error that the compatibility shim exists to prevent, and the Given ("the shim has run") sets up no state of the domain.
Keep the check as a plain regression test, without the `except`.

**A failure without its reason.**

```python
assert decision.is_error()
```

A rejection for the wrong rule passes too.
Compare with the domain reason, `Error(Overdraft())`.

## Two traps beyond a single assertion

- **Scenario Outline:** an expected column filled from the production path makes every row compare the code with itself. Choose the expected values independently.
- **The wrong level:** a rule seen only inside the decider is not shown where a user meets it. Add a scenario that drives the overdrawing withdrawal through the service.
