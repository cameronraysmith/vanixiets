# Models and computation

Read this when choosing the tools for simulation, inference or a trained network, or where such work runs.
How Python calls Rust and Julia, and how tables pass between them, is in `preferences-python-development`, `02-interface-to-rust-and-julia.md`.

| Role | Tool | State | Why | What would change it | Checked |
|---|---|---|---|---|---|
| The interface for modelling | Python, as a thin layer over Rust and Julia | Ready | People and libraries for modelling meet there | | |
| Simulation of jump processes | JumpProcesses.jl, in Julia | Ready | The reference against which any later kernel in another language is compared | | 2026-12-26 |
| Inference from simulations | BayesFlow on JAX | Ready | Its diagnostics, calibration and coverage, are the evidence for a statistical claim (`preferences-validation-assurance`, "Evidence for two parts together") | | 2026-12-26 |
| Serving a trained network from Rust | Burn, with burn-onnx to import a network | Usable; the import of a network trained in Python is not tried | No Python is needed where the network runs | Decide on a benchmark of the one component, not on the preference for Rust. Burn's README announces breaking changes | 2026-12-26 |
| Work that needs many machines or graphics processors for a short time | Modal | Usable | Machines are rented by the second | Keep it behind an interface of your own that says "run this image on these inputs", so that another provider can take its place | 2026-12-26 |
| A Rust program with no Python in it calls Julia | [jlrs](https://github.com/Taaitaaiger/jlrs), with [its tutorial](https://github.com/Taaitaaiger/jlrs-tutorial) | Usable | Julia runs inside the program's own process, and no second language stands between | The first program that needs this proves the path, by both ways for a batch under "Traps", beside the time of the computation itself, and writes down here what it showed. Its releases remove calls, so keep it behind an interface of your own; Python calling Julia is the way back | 2026-12-26 |

Naming a service here is no order to rent it: spending money is decided by a person, each time.

A model is rewritten in Rust only when a benchmark of that component calls for it, never as a goal of its own.

## Traps

- **jlrs fetches the Julia package JlrsCore at its first start** unless `JLRS_CORE_NO_INSTALL` is set, and it panics when the package is missing or of another version (seen at 0.25.0).
  Put the package into Julia's depot beforehand and set that variable, so that a build and a start without network work.
- **Every call into Julia through jlrs is unsafe Rust** (seen at 0.25.0): the caller roots each value in a scope, and a Julia exception that jumps over a Rust frame with pending drops is undefined behaviour.
  The process has one Julia runtime, which cannot be started again after it stops.
- **A batch comes from Julia into Rust in two ways** (read at jlrs 0.25.0, in its tutorial's `05-arrays/create-arrays.md`, and in arrow-rs).
  Columns of fixed-width numbers: Rust allocates the batch and lends it to Julia with `TypedArray::from_slice`, a Julia function fills it in place, and after the loan `Buffer::from_vec` of arrow-rs takes the `Vec` without a copy.
  Rust owns that memory throughout, so Julia's collector frees nothing that Lance is reading; the condition is that Julia keeps no reference to the array after the loan, which nothing but the caller ensures.
  Everything else, strings, missing values and tables built in Julia, goes through Arrow.jl's C stream with one copy of each batch ([`data.md`](data.md), which also has the trap with threads).

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| Calling Rust from Python, and Julia from Python | PyO3, juliacall | `preferences-python-development`, `02-interface-to-rust-and-julia.md` |
| Where Julia runs | Inside the process of the program that calls it; in a process of its own in three named cases only | `preferences-python-development`, `02-interface-to-rust-and-julia.md` |
| Python tooling and types | uv, ruff, pytest, basedpyright, beartype | `preferences-python-development` |
