# Python as the interface to Rust and Julia

Read this when Python code calls Rust or Julia, when releasing a Rust library to PyPI, or when large arrays or tables pass through Python.

## What Python is for

In new work, Python has two jobs:

- **A thin layer over a Rust core.** The rules of the domain live in Rust, and Python offers them to people who work in Python and to PyPI. The execution happens in Rust.
- **The common interface for modelling.** JAX and BayesFlow live in Python; simulations that Julia does well are called from it. Python arranges the steps, and each language does its own part.

In new work, put domain rules in Rust, and keep in Python what only its libraries offer.
The codebase keeps a type-checked Lean specification of its types and architecture in either case (`preferences-theoretical-foundations`); where rules live in Python, the Python code is what mirrors it.
A project that is already Python by design stays Python, and the rest of this skill applies to it.

## Do not let data become Python objects

A Python layer over Rust or Julia is fast as long as it passes references to buffers.
It becomes slow, and large, the moment rows turn into Python objects, and nothing warns you.

- Pass Arrow arrays, record batches and streams, or numpy views, never lists of numbers or dictionaries of rows.
- Avoid `to_pylist`, `iterrows`, `apply` with a Python function, and loops over rows on anything that grows with the data.
- Know which conversions copy: `to_pandas` and `to_numpy` often do, and `to_numpy(zero_copy_only=True)` fails instead of copying silently.
- Prefer a stream of record batches to one large table, so that memory stays bounded by the batch.
- Check it: compare buffer addresses in a test, as below, or watch peak memory while the number of rows grows.

[03-arrow-zero-copy-boundary.md](03-arrow-zero-copy-boundary.md) goes through the conversions one by one: what copies, why, and what to do.

## Calling Rust

Build the module with PyO3.
Keep the crate that holds the bindings thin: convert arguments, call the core crate, convert the result and map the errors.
The core crate does not depend on PyO3, so the Rust service and the command line use the same code.

- Exchange tables through Arrow's PyCapsule interface, which pyarrow, Polars and others accept. The `pyarrow` support in arrow-rs and the `pyo3-arrow` crate both implement it.
- Release the interpreter lock around work that does not touch Python objects.
- Map each Rust error type to a Python exception on purpose, and never let a panic be the error path.
- Ship type stubs, so basedpyright checks the callers.
- For PyPI, build wheels with maturin, against the stable ABI (`abi3`) when the module's needs allow it, so one wheel serves several Python versions.
- Inside Nix, `preferences-nix-checks-architecture` has the recipe, in `references/derivation-patterns.md`: it assembles the wheel without compiling its dependencies again.

## Calling Julia

`juliacall`, the Python side of PythonCall.jl, runs Julia inside the Python process.
A Julia array of plain numbers supports numpy's array interface, so `numpy.asarray` gives a view, and pyarrow can build a column over that view:

```python
import os

os.environ.setdefault("PYTHON_JULIACALL_HANDLE_SIGNALS", "yes")

import numpy as np
import pyarrow as pa
from juliacall import Main as jl

jl.seval("simulate(n) = collect(range(0.0, 1.0; length = n))")

result = jl.simulate(1_000)
values = np.asarray(result)
column = pa.Array.from_buffers(pa.float64(), len(values), [None, pa.py_buffer(values)])

address = int(jl.UInt(jl.pointer(result)))
assert column.buffers()[1].address == address
```

The last two lines are the check that nothing was copied; keep them in a test.
This ran with juliacall 0.9.37, numpy 2.5.5 and pyarrow 27.0.0, and the column stayed valid after both languages had collected their garbage.

What to know before relying on it:

- **Arrow.jl cannot hand over its arrays this way.** On 2026-12-23 it had no export through Arrow's C Data Interface, in its release or on its main branch; pull requests that add it were open (apache/arrow-julia #603 to #607). Until one lands, have Julia fill flat buffers, as above, or send Arrow IPC bytes, which copies.
- **Nested arrays do not view.** A vector of vectors arrives as Python objects. Have Julia return one flat vector of values and one of offsets, and build a list array from the two.
- **Matrices are column-major.** `numpy.asarray` of a Julia matrix is Fortran-ordered; making it row-major copies.
- **The view keeps Julia's memory alive.** Python holds the buffer until the last array or table over it is gone, so drop references between batches and watch memory over a long run.
- **Threads.** Set `PYTHON_JULIACALL_THREADS` before the import. Combining Julia threads with Python threads is experimental in juliacall.
- **Start-up.** The first call pays for starting Julia and compiling, so keep one process alive for many batches.

Writing the result to a Lance table still encodes and copies it.
Sharing memory ends at the file; what it saves is the copies before that.

### Building Julia packages with Nix

Manifest2Nix.jl (`aniva/Manifest2Nix.jl` on Codeberg) builds a Julia project and its dependencies from a lock file, offline and precompiled.
By default juliacall resolves and downloads its Julia packages itself, at first use, which a Nix build cannot allow.
Setting both `PYTHON_JULIACALL_EXE` and `PYTHON_JULIACALL_PROJECT` turns that off, and the project must then already contain PythonCall.jl.
That is where packages built with Nix would be joined to Python, but no recipe for it has been tested here, so prove it before relying on it.

## Choosing where numerical code goes

Leave a component in the language whose libraries carry it, and join the parts through Arrow.
Porting one, for example from Python to Julia's Lux.jl or Rust's Burn, is a decision to make on a benchmark of that component, not on the preference for Rust.
