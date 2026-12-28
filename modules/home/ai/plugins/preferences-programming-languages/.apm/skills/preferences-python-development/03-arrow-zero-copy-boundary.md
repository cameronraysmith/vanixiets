# Where Arrow data is copied after all

Read this when Arrow data passes between Python libraries, into NumPy, pandas or JAX, or across a PyO3 module, and the copies or the memory matter.

A *copy* allocates a second buffer for data that already has one.
*Materializing* builds a Python object for every value or row, which costs far more than a copy.

What is said here of sharing or copying in NumPy, pandas, Polars and JAX was checked by comparing buffer addresses, or by asking for no copy.
The checks ran with pyarrow 27.0.0, NumPy 2.5.5, pandas 3.1.2, Polars 2.2.0 and JAX 0.12.2, on a CPU.
The rest of what is said here comes from the libraries' documentation.
Check again on your versions: a test that compares two addresses takes a few lines.

## Passing data between libraries

- **Use the PyCapsule interface.**
  Pass any object with `__arrow_c_stream__` or `__arrow_c_array__` directly, for example to `pa.RecordBatchReader.from_stream`.
  Integer pointers share the memory but can leak it, and files or IPC bytes encode and copy.
  Reading copies too, except uncompressed Arrow IPC from a memory map or a buffer.
  A capsule can be consumed only once.
- **Do not collect a stream between a query and a writer.**
  `collect()`, `read_all()`, `to_table()` and `pa.table(df)` hold the whole result in memory even where no buffer is copied.
  Pass batches on with `execute_stream()` in DataFusion and `to_batches()` in Lance.
  For large DataFusion results prefer `execute_stream()` to `pa.RecordBatchReader.from_stream(df)`, which drains the partitions one after another while the rest wait in memory.
  One measured exception is Polars into Lance's `merge_insert`: collect first when the table fits in memory.
  For slow or failing queries over Lance, see `preferences-data-modeling`, `references/datafusion-polars-lance.md`.
- **Fix one string type in the table's schema.**
  Arrow has strings with 32-bit offsets, with 64-bit offsets, as views and dictionary-encoded, and changing between them builds new buffers.
  Ask the producer for the type through `requested_schema`, which it may ignore, so check the schema that arrives.
  Polars holds views, but its `to_arrow()` returns `large_string` by default; its stream interface and `to_arrow(compat_level=pl.CompatLevel.newest())` give `string_view`.
- **Do not load a table to query it.**
  `ctx.from_arrow(dataset.to_table())` reads every row and column before the filter runs.
  Register a table provider, such as pylance's `FFILanceTableProvider`, so that the scan receives the filter and the columns.

## Turning data into Python objects

- **Keep `to_pylist()`, `to_pydict()` and `as_py()` for tests, display and small metadata.**
  Building a table from a list of dictionaries costs the same in the other direction.
- **Do not call Python per value**: `map_elements` in Polars, `apply(axis=1)` or `iterrows` in pandas, or a DataFusion function that loops over values.
  Use the engine's own expressions first, then a function over whole arrays (`pyarrow.compute`, or a NumPy ufunc in `map_batches`), then a function written in Rust.
- **Do not validate bulk data as a list of Pydantic models or dataclasses.**
  Check the Arrow schema for types and nullability, and the values with predicates over whole columns.

## NumPy

- `np.asarray(column)` shares or copies without saying which.
  Call `to_numpy()` on a `pa.Array`, which raises instead of copying, or `to_numpy(allow_copy=False)` on a Polars series.
- `pa.ChunkedArray.to_numpy()` accepts no such request, so convert its chunks one by one.
- A view needs a numeric type, no nulls and one chunk.
  Booleans always copy, because Arrow packs them as bits, and so does asking for a writable array.

## Joining chunks

- `ChunkedArray.combine_chunks()` copied even a single chunk; `Table.combine_chunks()` left columns that had only one chunk as they were.
- Let the producer choose batches of the size the consumer needs, and join once, at the end, when one contiguous array is required.

## pandas

- `table.to_pandas()` gathers columns of one type into one block, which doubles the memory.
  Integers with nulls become `float64`, and dates and times of day become Python objects, though timestamps do not.
- Keep the columns in Arrow with `to_pandas(types_mapper=pd.ArrowDtype)`.
  When NumPy columns are needed, `split_blocks=True` avoids the gathering, and `zero_copy_only=True` raises if a copy is still needed.

## Tensors in list columns

Store fixed-length vectors as `FixedSizeList`, whose values are one contiguous buffer, and take `to_tensor()`, which gives the two-dimensional shape without a copy.
A plain `to_numpy()` on such a column does not, and lists of variable length have to be stacked row by row.

## JAX through DLPack

`jax.dlpack.from_dlpack` does not always share the buffer:

- On a CPU, JAX copied a buffer that did not start on a 64-byte boundary, which includes most slices of an aligned one.
- Unless 64-bit values are enabled, it narrowed `float64` to `float32` in a new buffer, even with `copy=False`.
- pyarrow exports only numeric arrays without nulls, no `ChunkedArray`, and only data in CPU memory, so moving it to a GPU is always a transfer.

Produce the training type, often `float32`, before the hand-over, and pass a whole array or tensor and not a slice.
`copy=False` reports misalignment but not narrowing, so compare the type as well.
Do not write to the source afterwards, because JAX assumes that its arrays never change.

## Writing a PyO3 module

- Take and return Arrow streams, not `Vec<f64>` or lists of dictionaries, which convert every element.
  `arrow-pyarrow` reads any object with the stream interface as a `RecordBatchReader`, and `pyo3-arrow` does the same without requiring pyarrow.
- Test the boundary in both directions: the schema that comes back equals the one that went in, and a column that should be shared has the same buffer address.
