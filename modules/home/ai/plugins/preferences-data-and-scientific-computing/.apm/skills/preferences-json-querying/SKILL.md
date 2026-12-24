---
name: preferences-json-querying
description: Choosing between jaq and DuckDB for JSON at a shell, and the traps of both. Load when querying, reshaping, joining or editing JSON or NDJSON files from the command line.
---

# JSON querying

For work at a shell; which engine an application embeds is in `preferences-data-modeling`.
Where they are not installed, `nix shell nixpkgs#duckdb nixpkgs#jaq` provides both.

- **jaq**, rather than jq, to extract, filter, reshape or edit JSON, and in pipelines.
- **DuckDB** to aggregate, to join, to use window functions, and to combine JSON with CSV or Parquet.
  Convert a large file to Parquet first when it will be queried more than once.

## jaq is not jq in every detail

Checked with jaq 3.2:

- It lacks `INDEX`, `IN`, `SQL`, `tostream`, `fromstream`, `input_line_number`, `--stream` and `--seq`, and stops with an error on them.
  Use jq for a script that needs one, or for a single JSON value too large for memory.
- It runs the filter once for each file, so `-s` and `[inputs]` with several files give one array per file, where jq gives one for all.
  Write `cat a.json b.json | jaq -s '…'`, or bind a second file with `--slurpfile`, for example for a lookup.
- Without `-i`, an update such as `.version += 1` only prints the result.
- **`-i` writes back whatever the filter outputs**, so `jaq -i .name file.json` leaves only the name, and a filter without output, such as a `select` that matches nothing, leaves an empty file.
  Run the filter without `-i` first, and keep a copy of a file that is not under version control.
  An error in the filter leaves the file as it was.
  Name the real file, not a symbolic link: the link is replaced by an ordinary file, and the file it pointed to stays unchanged.

## DuckDB changes values when it guesses types

Checked with DuckDB 1.5:

- Strings that look like dates become dates, integers of 2^64 and above lose digits, and a key that is missing in one record comes back as `null`.
  Where the values must survive, name the types: `read_json('f.json', columns={id: 'VARCHAR', body: 'JSON'})`.
  Keys not named there are left out.
- Types come from a sample of the first records, so a later record of another type or with a new key stops the query.
  `sample_size=-1` reads everything first.
  `ignore_errors=true` hides the problem instead: a broken line becomes a row of nulls, and a new key disappears.
- `COPY … TO 'f.json'` writes one object per line; add `(ARRAY true)` for a JSON array.
- `->>` and `json_extract_string` give text; `->` and `json_extract` give JSON, in which a string keeps its quotes.
