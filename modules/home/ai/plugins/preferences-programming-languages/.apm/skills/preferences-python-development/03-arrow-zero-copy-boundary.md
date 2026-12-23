# Where Arrow data is copied after all

Read this when Arrow data passes between Python libraries, into NumPy, pandas or JAX, or across a PyO3 module, and the copies or the memory matter.
[02-interface-to-rust-and-julia.md](02-interface-to-rust-and-julia.md) has the short rules and the way to call Rust and Julia; this file lists the places where they are broken without a warning.

Two costs are meant here.
A *copy* allocates a second buffer for data that already has one.
*Materializing* builds a Python object for every value or row, which costs far more than a copy.

The linked documentation was read in December 2026.
What is said here of sharing or copying in NumPy, pandas, Polars and JAX was also checked by comparing buffer addresses, or by asking for no copy, on a CPU with pyarrow 27.0.0, NumPy 2.5.5, pandas 3.1.2, Polars 2.2.0 and JAX 0.12.2.
Check again on your versions: a test that compares two addresses takes a few lines.

## Passing data between libraries

### Raw pointers or files instead of the PyCapsule interface

- **Mistake:** handing Arrow data over as integer pointers, or writing and reading it back inside one process.
- **Why it costs:** integer pointers share the memory but can leak it, which [the PyCapsule interface](https://arrow.apache.org/docs/format/CDataInterface/PyCapsuleInterface.html) was made to prevent. Writing a file or IPC bytes encodes and copies. Reading copies too, except that uncompressed Arrow IPC read [from a memory map or a buffer](https://arrow.apache.org/docs/python/ipc.html) shares that memory.
- **Do:** pass any object with `__arrow_c_stream__` or `__arrow_c_array__` directly, for example to `pa.RecordBatchReader.from_stream`. A capsule can be consumed only once.

### Collecting a stream

- **Mistake:** calling `collect()`, `read_all()`, `to_table()` or `pa.table(df)` between a query and a writer.
- **Why it costs:** the whole result sits in memory at once, even where no buffer is copied. [DataFusion](https://datafusion.apache.org/python/user-guide/dataframe/index.html) says so of `pa.table(df)`, and [Lance](https://lance.org/guide/read_and_write/) of `to_table()`.
- **Do:** pass batches on as they come, with `execute_stream()` in DataFusion and `to_batches()` in Lance. For large DataFusion results prefer `execute_stream()` to `pa.RecordBatchReader.from_stream(df)`, which drains the partitions one after another while the rest wait in memory.

### Two representations of the same strings

- **Mistake:** letting each library choose its own string type.
- **Why it copies:** Arrow has strings with 32-bit offsets, with 64-bit offsets, as views and dictionary-encoded, and changing between them builds new buffers. [Polars](https://docs.pola.rs/user-guide/misc/arrow/) holds views, but its `to_arrow()` returns `large_string` by default.
- **Do:** fix one string type in the table's schema, and ask the producer for it through `requested_schema`. The producer may ignore the request, so check the schema that arrives. From Polars, the stream interface and `to_arrow(compat_level=pl.CompatLevel.newest())` both give `string_view`.

### Loading a table to query it

- **Mistake:** `ctx.from_arrow(dataset.to_table())` before a DataFusion query.
- **Why it costs:** every row and column is read before the filter runs.
- **Do:** register a table provider, so that the scan stays in Rust and receives the filter and the columns. pylance includes [`FFILanceTableProvider`](https://lance.org/integrations/datafusion/) for this.

## Turning data into Python objects

### Lists and dictionaries of rows

- **Mistake:** `to_pylist()`, `to_pydict()`, `as_py()` in a loop, or building a table from a list of dictionaries.
- **Why it costs:** each creates a Python object per value, in both directions.
- **Do:** express the step as an Arrow compute function or in the query engine. Keep these calls for tests, display and small metadata.

### Python functions called per value

- **Mistake:** `map_elements` in Polars, `apply(axis=1)` or `iterrows` in pandas, or a DataFusion function that loops over values.
- **Why it costs:** the function is called once per value or row, on Python objects. [DataFusion](https://datafusion.apache.org/python/user-guide/common-operations/udf-and-udfa.html) calls this conversion one of its slowest operations, and [Polars](https://docs.pola.rs/user-guide/expressions/user-defined-python-functions/) and [pandas](https://pandas.pydata.org/docs/user_guide/basics.html#iteration) warn of the same.
- **Do:** use the engine's own expressions first, then a function over whole arrays, such as `pyarrow.compute` or a NumPy ufunc in `map_batches`, then a function written in Rust.

### A model object per row

- **Mistake:** validating or storing bulk data as a list of Pydantic models or dataclasses.
- **Why it costs:** every row becomes an object on the way in and again on the way out.
- **Do:** check the Arrow schema for types and nullability, and the values with predicates over whole columns. Keep row models for configuration, requests and small records.

## Converting to NumPy, pandas and JAX

### NumPy

- **Mistake:** `np.asarray(column)`, which shares or copies without saying which.
- **Why it copies:** a view needs [a numeric type and no nulls](https://arrow.apache.org/docs/python/numpy.html), in one chunk. Booleans are packed as bits, so they always copy. Asking for a writable array copies, because Arrow data is immutable.
- **Do:** call `to_numpy()` on a `pa.Array`, which raises instead of copying, or `to_numpy(allow_copy=False)` on a Polars series. `pa.ChunkedArray.to_numpy()` accepts no such request, so convert its chunks one by one. Afterwards, [indexing with an array or a mask](https://numpy.org/doc/stable/user/basics.copies.html) copies, while slicing does not.

### Joining chunks

- **Mistake:** calling `combine_chunks()` to be safe, or once per batch.
- **Why it copies:** it writes the chunks into a new buffer. `ChunkedArray.combine_chunks()` did so even for a single chunk; `Table.combine_chunks()` left columns that had only one chunk as they were.
- **Do:** let the producer choose batches of the size the consumer needs and process them one at a time. When one contiguous array is required, join once, at the end.

### pandas

- **Mistake:** `table.to_pandas()` with default arguments on a large table.
- **Why it copies:** pandas gathers columns of one type into one block, which [doubles the memory](https://arrow.apache.org/docs/python/pandas.html#reducing-memory-use-in-table-to-pandas). Integers with nulls become `float64`, and dates and times of day become Python objects, though timestamps do not.
- **Do:** keep the columns in Arrow with [`to_pandas(types_mapper=pd.ArrowDtype)`](https://pandas.pydata.org/docs/user_guide/pyarrow.html). When NumPy columns are needed, `split_blocks=True` avoids the gathering, and `zero_copy_only=True` raises if a copy is still needed.

### Tensors in list columns

- **Mistake:** storing fixed-length vectors as lists of variable length, and stacking the rows in Python.
- **Why it costs:** each row becomes an array of its own, and stacking copies them all.
- **Do:** store them as `FixedSizeList`, whose values are one contiguous buffer, and take [`to_tensor()`](https://arrow.apache.org/docs/python/dlpack.html), which gives the two-dimensional shape without a copy. A plain `to_numpy()` on such a column does not.

### JAX through DLPack

- **Mistake:** assuming that `jax.dlpack.from_dlpack` shares the buffer.
- **Why it copies:** on a CPU, JAX copied a buffer that did not start on a 64-byte boundary, which includes most slices of an aligned one. Unless [64-bit values are enabled](https://docs.jax.dev/en/latest/101/default_dtypes.html), it also narrowed `float64` to `float32` in a new buffer, even with `copy=False`. pyarrow exports only data in CPU memory this way, so moving it to a GPU is always a transfer.
- **Do:** produce the training type, often `float32`, before the hand-over, and pass a whole array or tensor and not a slice. `copy=False` reports misalignment but not narrowing, so compare the type as well. pyarrow exports only [numeric arrays without nulls](https://arrow.apache.org/docs/python/dlpack.html), and a `ChunkedArray` not at all. Do not write to the source afterwards: [JAX](https://docs.jax.dev/en/latest/_autosummary/jax.dlpack.from_dlpack.html) assumes that its arrays never change.

## Writing a PyO3 module

- **Mistake:** taking `Vec<f64>` or a list of dictionaries as an argument, or returning one.
- **Why it copies:** a Python list becomes a `Vec` by converting every element, and [PyO3](https://pyo3.rs/latest/conversions/tables.html) notes that cost for all such arguments.
- **Do:** take and return Arrow streams. [`arrow-pyarrow`](https://docs.rs/arrow-pyarrow/latest/arrow_pyarrow/) reads any object with the stream interface as a `RecordBatchReader`, and its documentation recommends that over whole tables. [`pyo3-arrow`](https://docs.rs/pyo3-arrow/latest/pyo3_arrow/) does the same without requiring pyarrow.

Do all the work on a batch inside one [`Python::detach`](https://pyo3.rs/latest/performance.html) call, so that other Python threads keep running, and never call back into Python for each row.

Test the boundary in both directions: the schema that comes back equals the one that went in, and a column that should be shared has the same buffer address.
