"""A stand-in for gh: records each call in $FAKE_GH_STATE/calls.jsonl and keeps one pull request's state there."""

import json
import os
import shutil
import sys

state = os.environ["FAKE_GH_STATE"]
args = sys.argv[1:]
with open(os.path.join(state, "calls.jsonl"), "a") as calls:
    calls.write(json.dumps(args) + "\n")

pr = os.path.join(state, "pr")
if args[:2] == ["pr", "view"]:
    if not os.path.exists(pr):
        print("no pull requests found", file=sys.stderr)
        sys.exit(1)
    if "state" in args:
        with open(os.path.join(state, "state")) as handle:
            print(handle.read().strip())
    else:
        print("7 https://example.invalid/pull/7")
elif args[:2] == ["pr", "create"]:
    shutil.copyfile(args[args.index("--body-file") + 1], os.path.join(state, "body.md"))
    with open(pr, "w") as handle:
        handle.write(args[args.index("--head") + 1])
elif args[:2] == ["pr", "merge"]:
    pass
else:
    print(f"fake gh: unexpected call {args}", file=sys.stderr)
    sys.exit(2)
