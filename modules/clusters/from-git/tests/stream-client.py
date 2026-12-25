"""Follow server-sent events for ever: stream-client.py URL resume|forget.

Prints one JSON line per complete event and per lost connection. After a lost
connection it waits as long as the server asked for and connects again, naming
the last event it saw, as a browser does, unless told to forget it.
"""

import json
import sys
import time
import urllib.request

url, mode = sys.argv[1:]
last, wait, connection = None, 1.0, 0


def say(**line):
    print(json.dumps({"at": time.time(), "connection": connection, **line}), flush=True)


while True:
    connection += 1
    headers = {}
    if mode == "resume" and last is not None:
        headers["Last-Event-ID"] = last
    try:
        request = urllib.request.Request(url, headers=headers)
        with urllib.request.urlopen(request, timeout=10) as stream:
            fields = {}
            for line in stream:
                name, _, value = line.decode().rstrip("\n").partition(": ")
                if name:
                    fields[name] = value
                    continue
                # An empty line ends an event; what a cut leaves is no event.
                if "retry" in fields:
                    wait = int(fields["retry"]) / 1000
                if "data" in fields:
                    last = fields["id"]
                    say(id=int(last), **json.loads(fields["data"]))
                fields = {}
        say(lost="closed by the server")
    except OSError as error:
        say(lost=str(error))
    time.sleep(wait)
