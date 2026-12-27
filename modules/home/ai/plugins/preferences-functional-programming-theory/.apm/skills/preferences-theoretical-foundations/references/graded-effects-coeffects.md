# Graded effects and coeffects

A **grade** is an index in the type that says more about a computation than its result type does.
Use the word for the two below only, and say which one where it matters.

| | Effect grade | Coeffect grade |
|---|---|---|
| Says | What the computation may do | What it demands of each input or of its context |
| Examples | Reads the network; at most two queries | Used once, not at all, or without limit; needs a clock |
| Stands on | The result | Each parameter or captured value |
| Composes by | One operation, along the sequence of steps, with an order for "at most" | Two: multiplication where one use is nested in another, addition where a value is used in two places |
| Algebra | Ordered monoid, grading a monad | Ordered semiring, grading a comonad |

A function that calls another `n` times, each call using its argument `m` times, uses the argument `n · m` times.
With the semiring `{0, 1, ω}` the checker knows unused, used once, and used without limit.

## Using it

- **Keep two annotations.** An effect type on the result does not say how often a token may be used, and a linear parameter does not say that the function writes to disk.
- In most languages part of this is already there: Rust's ownership limits the use of a value (a moved value is used at most once), and a capability passed as a parameter shows what the function can do.
  Add grading beyond that only where exceeding the bound does harm, such as an idempotency key used twice, a budget, or a secret that may be read once.
- Where the type cannot carry the grade, count it in the handler and assert the bound in a test.
- An exact count and an upper bound are different grades; say which one is meant.
  Branches of different cost have a common upper bound and no common exact count.

## How the two interact

Where both are in one type system, a rule has to say how an effect inside a repeated or discarded use counts.
The literature gives it as a graded distributive law between the two (Gaboardi and others).
A distributive law is not an adjunction, and it is not a duality that would let one grade be computed from the other.
