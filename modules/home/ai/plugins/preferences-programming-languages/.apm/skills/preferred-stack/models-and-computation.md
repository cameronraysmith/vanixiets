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

Naming a service here is no order to rent it: spending money is decided by a person, each time.

A model is rewritten in Rust only when a benchmark of that component calls for it, never as a goal of its own.

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| Calling Rust from Python, and Julia from Python | PyO3, juliacall | `preferences-python-development`, `02-interface-to-rust-and-julia.md` |
| Python tooling and types | uv, ruff, pytest, basedpyright, beartype | `preferences-python-development` |
