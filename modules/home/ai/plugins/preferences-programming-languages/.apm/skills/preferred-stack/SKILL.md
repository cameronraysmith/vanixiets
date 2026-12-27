---
name: preferred-stack
description: Use when choosing a library, tool, service or language for a role in new work, or when checking whether a tool that a text names is still the preferred one. An index by role with the present choice, how ready it is, why, what would change it and when it was last checked; the theory and the conventions of use stay in the skills each entry names.
---

# Preferred stack

One best estimate of the tool for each role, for new work and for parts that are being replaced anyway.
An existing project's tools win, and whether it moves is decided for that project.

The stack changes fast and the theory slowly, so this skill holds only the choices.
Why a role exists and how its tool is used stand in the skill that each entry names, and the laws the tools serve in `refinement-driven-development`, `references/the-laws.md`.

## Index by role

| Page | Roles | Choices today |
|---|---|---|
| [`specification-and-evidence.md`](specification-and-evidence.md) | Specification, comparing code with it, tests, models of a design, proofs | Lean 4, proptest, cargo-nextest, Veil, Charon and Aeneas |
| [`application.md`](application.md) | A service or tool in Rust: domain types, decisions, stored and sent forms, state, long-running work, access rules, its surfaces | Rust, nutype, fmodel-rust, serde, Turso, duroxide, Cedar, axum, clap, rmcp |
| [`data.md`](data.md) | Tables, queries, what was built from what, formats from outside | Arrow, Lance, DataFusion, a ledger table |
| [`models-and-computation.md`](models-and-computation.md) | Simulation, inference, trained networks, rented machines | Python as the interface, Julia, JumpProcesses.jl, BayesFlow on JAX, Burn |
| [`web-and-documents.md`](web-and-documents.md) | Web interfaces, hosting, documentation sites, figures | Datastar, CUBE CSS with Open Props, mdBook, LikeC4, Typst, Mermaid |
| [`builds-and-operations.md`](builds-and-operations.md) | Builds, checks, continuous integration, telemetry, clusters, secrets | Nix flake checks, crate2nix, OpenTelemetry, GreptimeDB, Perses |

## Reading an entry

| State | Meaning |
|---|---|
| Ready | Adopt now |
| Usable | It works, but it is young, changing or thinly maintained: keep it behind an interface of your own and know the way back |
| On trigger | Wait for the named event |
| Ours | No library does it; it is written in the project |
| Documented alternative | Not the first choice for new work; its skill stays valid for projects that use it and for the case the entry names |
| Open | Not settled; neither candidate is wrong |

- **Checked** is the day on which the entry's state was last looked up in the tool's own source, documentation or registry.
  Look again before you depend on an entry whose day is old, and correct the entry.
- **No version numbers.**
  A project's lock file says what it uses.
  Where versions must move together the entry says so in words, and a trap names the release it was seen at, so that it can be taken out when it is gone.
- **"Tried" marks a state that rests on a run of the tool** in a program of ours; every other state comes from the tool's documentation and registry.
  "Seen at" means found at that release, by a run of ours or in the tool's source.
  A state without "tried" is an invitation and no warning: use the tool for its role, and write into the entry what the first use showed.
- Each page ends with the roles that another skill owns; for those the choice is named here and its reason stands there.

## What each law needs from the stack

| Question | Law | What enables it | Evidence |
|---|---|---|---|
| Does meeting the specification give what is wanted? | L1, world | Lean, with each term's meaning in the world written beside it | Review, reading back blind |
| Do the parts add up to the whole? | L2, contracts | Lean structures | Type-checking; proofs where cheap |
| Which states and operations exist? | the laws of each algebra | Rust enums and structs, nutype | The compiler, proptest |
| Does the code do what the contract says? | L3, behaviour | Lean functions run beside the Rust | proptest on the same cases; Charon and Aeneas when a proof is earned |
| Does stored data mean the same fact? | L4, L5 | serde, serde_arrow, Turso `CHECK`, Lance | Round trips through the real store |
| What happens to old data? | L6, evolution | Old formats read into new types | Migrations run on recorded rows |
| May I update instead of computing again? | L7, change | Computing again by default; dbsp when that is too slow | Agreement with the full computation |
| May I split the work? | L8, parts | DataFusion; Ballista beyond one machine | proptest; integer or exact sums |
| Is a retry harmless? | L9, retry | Unique keys in Turso, duroxide activities | Tests that repeat after another write, and after a crash |
| Is this result current, and what made it? | L10, rebuild | A ledger table, Nix store paths | Rebuild and compare |
| How likely is it right, and what do two such claims give together? | L11, evidence | The diagnostics of the inference library, which give one part its probability | Calibration and coverage, each with the data it used |
| Does it survive every order of events? | no numbered law | Veil | Model checking, then a proof where earned |
| Who may do this? | no numbered law | Cedar | Tests of the policy |
| How is it served? | L5 at each surface | axum, Datastar, clap, rmcp | One test through the whole path |
| Does every clause have a check that can fail? | no numbered law | Nix flake checks, GreptimeDB, Perses | A planted fault per check; alerts |

## Changing an entry

1. Look the tool up where it is made: a local clone of its source, its registry, its release notes. Never write a state from memory.
2. Change the entry and its day. If the choice itself changes, say in the last column of the old entry what took its place, or remove it when no project uses it any more.
3. Change the skill that owns the role only where it names the tool; the rule it states stays.
4. A choice that a person has decided is changed by that person, not by a newer release.
