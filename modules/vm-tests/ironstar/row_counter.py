"""An analysis program for modules/vm-tests/ironstar.nix: counts the rows it is given, slowly."""

import sys
import time

import pyarrow

rows = pyarrow.ipc.open_stream(sys.stdin.buffer).read_all()
# Long enough for the test to kill the server meanwhile.
time.sleep(5)
schema = pyarrow.schema([pyarrow.field("counted", pyarrow.uint32())], metadata={"worker": "row-counter"})
counted = pyarrow.table([pyarrow.array([rows.num_rows], pyarrow.uint32())], schema=schema)
with pyarrow.ipc.new_stream(sys.stdout.buffer, schema) as writer:
    writer.write_table(counted)
