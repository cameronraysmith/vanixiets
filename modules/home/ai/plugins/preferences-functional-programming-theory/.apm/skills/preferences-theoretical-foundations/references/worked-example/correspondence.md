---
title: Correspondence between Limit.lean and limit.py
---

# A graded program in Lean, and the Python program it specifies

Read this for a small example of grades in types, of an event type that depends on the command, and of a read model with a proved law.
`spec-anchored-architecture`, `references/worked-map.md`, is the example for the map of an ordinary system.

The program infers the rate of a random process from one observation, by simulating the process many times.
With a death rate of 1 the count settles to a mean of `λ`, so the result can be checked against the true rate, and the seed is fixed.

- `lake build` checks `Limit.lean`, which uses core Lean only and contains no `sorry` and no added axiom.
- `uv run limit.py` runs the simulation, after checking its laws at import.
- Nothing in this directory runs the two on the same cases, so their agreement rests on reading.
  `refinement-driven-development`, `references/run-both-sides.md`, shows how such a comparison is made.

| Obligation | In `Limit.lean` | In `limit.py` |
|---|---|---|
| A step costs two draws | In its type: `propose : … → Prog draws ⟨2, 0⟩ Command`; `forget_grade` shows that every run costs what the type says | The handler counts while running |
| A birth command yields no death event | `moveOf : (r : Reaction) → Moved r` cannot be written otherwise, and `decideBD` calls it; the type of `decideBD`, `List Event`, would not by itself reject a wrong move | A string comparison in `decide`; nothing would report a wrong pair |
| Every event is handled | `evolveBD` does not compile with a case missing | `raise AssertionError` at the end of `evolve` |
| A program uses only its declared effects | The signature is a parameter of `Prog` | Seen only by running it |
| The read model can be merged | `project_hom`, from `fmap_hom`, for any associative operation with a unit; the summary counts in `Nat` | Checked on one split of one log, with a tolerance, because the summary adds floats |
| The cost of a whole run | Not in a type: `tossAgain_has_no_static_grade` shows on a small program why | Counted, and printed at the end |

An implementation in Rust would be written by hand from the same file, and a lift back into Lean is a further step for a promise that earns it (`refinement-driven-development`).
