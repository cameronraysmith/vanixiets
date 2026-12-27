# Python as the interface to Rust and Julia

Read this when Python code calls Rust or Julia, when releasing a Rust library to PyPI, or when deciding where numerical code goes.

Pass Arrow arrays, streams of record batches or numpy views across the boundary, never lists of numbers or dictionaries of rows.
[03-arrow-zero-copy-boundary.md](03-arrow-zero-copy-boundary.md) lists what copies after all, and what to do.

## Calling Rust

Build the module with PyO3, in a thin crate of its own: it converts arguments, calls the core crate, converts the result and maps the errors.
The core crate does not depend on PyO3, so the Rust service and the command line use the same code.

- Exchange tables through Arrow's PyCapsule interface; the `pyarrow` support in arrow-rs and the `pyo3-arrow` crate both implement it.
- Do all the work on a batch inside one `Python::detach` call, so that other Python threads keep running, and never call back into Python for each row.
- Map each Rust error type to a Python exception on purpose, and never let a panic be the error path.
- Ship type stubs, so basedpyright checks the callers.
- For PyPI, build wheels with maturin, against the stable ABI (`abi3`) when the module's needs allow it, so one wheel serves several Python versions.
- Inside Nix, `preferences-nix-checks-architecture` has the recipe, in `references/derivation-patterns.md`: it assembles the wheel without compiling its dependencies again.

## Calling Julia

Python runs the work and calls Julia as a library inside its own process: `juliacall`, the Python side of PythonCall.jl, runs Julia there.
A Rust program with no Python in it calls Julia inside its own process too, through jlrs (`preferred-stack`, `models-and-computation.md`).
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

Before relying on it:

- **Arrow.jl hands over whole tables through Arrow's C data and C stream interfaces** (read in the documentation of its release 3.0.0, `docs/src/cdata.md`). `Arrow.export_stream!` exports any Tables.jl table as a stream of record batches, which pyarrow imports. Vectors of plain integers and floats cross without a copy; missing values, booleans, dates, string offsets and fixed-size lists are built into new buffers. Pull every batch on the calling Julia thread: that page warns that Julia adopting another library's threads can deadlock on Julia 1.12 and 1.13. A flat vector of numbers needs none of this; the view above is enough.
- **Nested arrays do not view.** A vector of vectors arrives as Python objects. Have Julia return one flat vector of values and one of offsets, and build a list array from the two.
- **Matrices are column-major.** `numpy.asarray` of a Julia matrix is Fortran-ordered; making it row-major copies.
- **The view keeps Julia's memory alive.** Python holds the buffer until the last array or table over it is gone, so drop references between batches and watch memory over a long run. Julia frees the memory only when it collects; see the costs below.
- **Threads.** Set `PYTHON_JULIACALL_THREADS` before the import. Combining Julia threads with Python threads is experimental in juliacall.
- **Start-up.** The first call pays for starting Julia and compiling, so keep one process alive for many batches.

Writing the result to a Lance table still encodes and copies it.
Sharing memory ends at the file; what it saves is the copies before that.

### Julia in the Python process or in its own

One compute-heavy Julia function was run on 4 CPU cores through three routes:

- Julia in its own process writing Arrow IPC to a pipe,
- Julia in the Python process handing over Arrow IPC bytes, and
- Julia in the Python process with views as above.

The runs used Julia 1.13.3, juliacall 0.9.37, Arrow.jl 2.8.1 and pyarrow 26.0.1, with batches of 4,000 rows.
Each configuration ran once, up to a million rows, so read these as sizes and not as precise figures.

- **Time per row was mostly the function's own computation.** With the cheaper of two workloads the three routes were within a few percent of each other; with the dearer one the separate process was up to a sixth slower per row than views.
- **Start-up and compilation cost tens of seconds** in these runs, which only many batches repay.
- **With views, memory grows during a run unless Julia collects after each batch.** Over a million rows without a collection, median memory rose from 2.05 GB in the first quarter of the run to 2.47 GB in the last, because Julia still held buffers that Python had finished with. Calling `jl.GC.gc(False)`, which collects only young objects, after each batch, for about 17 ms per batch, kept it between 2.01 and 2.03 GB. Peak memory still rises with the number of rows: in later runs with the collection, 20 of each size, its median was 1.45 GB for 4,000 rows and 2.08 GB for a million.

So Julia runs in the Python process, with one schema, plain arrays of numbers passed without a copy and no file between.
Do not expect a large gain in time from running Julia there when the function's own computation dominates, as it did in this one test.
Julia gets a process of its own in three cases only:

- a crash or growing memory in Julia must not end the run;
- Julia runs on another machine; or
- a second Julia project is needed, since one process can load only one.

Julia's own process hands over Arrow tables as a stream, and writes a file only where the data must outlive the process; in these runs it cost at most a sixth more time per row.
The three cases are a rule, not a result of these measurements.

### Building Julia packages with Nix

Manifest2Nix.jl (`aniva/Manifest2Nix.jl` on Codeberg) builds a Julia project and its dependencies from a lock file, offline and precompiled.
By default juliacall resolves and downloads its Julia packages itself, at first use, which a Nix build cannot allow.
Setting both `PYTHON_JULIACALL_EXE` and `PYTHON_JULIACALL_PROJECT` turns that off, and the project must then already contain PythonCall.jl.
That is where packages built with Nix would be joined to Python, but no recipe for it has been tested here, so prove it before relying on it.

## Choosing where numerical code goes

Leave a component in the language whose libraries carry it, and join the parts through Arrow.
Porting one, for example from Python to Julia's Lux.jl or Rust's Burn, is a decision to make on a benchmark of that component, not on the preference for Rust.
