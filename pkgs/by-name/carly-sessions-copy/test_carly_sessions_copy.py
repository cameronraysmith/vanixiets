"""carly-sessions-copy over invented sessions and two invented rules.

agent-session-mask judges the fleet's own rules in the same program.
"""

import json
import os
import pathlib
import subprocess
import sys
import tempfile

SECRET = "tok_" + "invented0123456789"
CALL = "A" * 200


def run(*args):
    done = subprocess.run([sys.argv[1], *map(str, args)], capture_output=True, text=True)
    return done.returncode, done.stdout + done.stderr


def session(name, *entries):
    header = {"type": "session", "id": name, "cwd": "/invented"}
    return "".join(json.dumps(e) + "\n" for e in [{"type": "title", "v": 1, "title": "t", "pad": "  "}, header, *entries])


def main():
    root = pathlib.Path(tempfile.mkdtemp())
    source, target = root / "carly/main/sessions", root / "target"
    source.mkdir(parents=True)
    target.mkdir()
    rules = root / "rules.json"
    rules.write_text(json.dumps({"credentialPatterns": {"invented": "tok_[a-z0-9]{10,}"}, "encodedBlobPattern": "[A-Za-z0-9+/]{129,}"}))

    entries = [
        {"type": "message", "id": "m1", "text": f"before {SECRET} after, Grüße"},
        {"type": "message", "id": "m2", "deep": [{"args": json.dumps({"k": SECRET})}], SECRET: 1},
        {"type": "message", "id": "m3", "toolCallId": CALL, "data": "A" * 200, "n": [1, 2.5, None, True]},
    ]
    whole = session("one", *entries)
    # The last line is being written, and it holds the secret.
    (source / "one.jsonl").write_text(whole + '{"type":"message","text":"' + SECRET)
    # A cut emoji: half of a surrogate pair.
    (source / "two.jsonl").write_text(session("two") + '{"type":"message","text":"\\ud83d older words"}\n')
    os.utime(source / "one.jsonl", (1_000_000_000, 1_000_000_000))
    # A hand copy of the same session, one of a session the source lacks,
    # and one of another session under a name the source has.
    (target / "one.jsonl").write_text(whole)
    (target / "one.jsonl").chmod(0o644)
    (target / "old.jsonl").write_text(session("old"))
    (source / "three.jsonl").write_text(session("three"))
    (target / "three.jsonl").write_text(session("another"))

    code, log = run(rules, root / "carly", target)
    assert code == 1 and "2 written, 0 unchanged, 1 not copied" in log, log
    assert "three.jsonl: the target holds another session" in log, log
    copied = (target / "one.jsonl").read_text()
    assert SECRET not in copied and copied.endswith("\n")
    got = [json.loads(line) for line in copied.splitlines()]
    want = [json.loads(line) for line in whole.splitlines()]
    assert len(got) == len(want) == 5
    assert [e.get("id") for e in got] == [e.get("id") for e in want]
    assert got[2]["text"] == "before **** after, Grüße"
    assert got[3] == {"type": "message", "id": "m2", "deep": [{"args": '{"k": "****"}'}], "****": 1}
    assert got[4] == {**entries[2], "data": "****"}
    status = (target / "one.jsonl").stat()
    assert status.st_mode & 0o777 == 0o600 and status.st_mtime == 1_000_000_000
    assert (target / "old.jsonl").read_text() == session("old")
    assert json.loads((target / "three.jsonl").read_text().splitlines()[1])["id"] == "another"
    assert target.stat().st_mode & 0o777 == 0o700
    # On purpose: long encoded text under an id key passes, elsewhere not.
    assert got[4]["toolCallId"] == CALL and got[4]["data"] == "****" and len(CALL) > 129
    print("ok: masked, cut to the last whole line, ids kept, only the same session replaced")

    (source / "three.jsonl").unlink()
    code, log = run(rules, root / "carly", target)
    assert code == 0, log
    before = {p.name: (p.stat().st_ino, p.stat().st_mtime_ns) for p in target.iterdir()}
    code, log = run(rules, root / "carly", target)
    assert code == 0 and "0 written, 2 unchanged, 0 not copied" in log, log
    assert before == {p.name: (p.stat().st_ino, p.stat().st_mtime_ns) for p in target.iterdir()}
    print("ok: a second run changes nothing")

    # With the stamp, a copy of the source's time is not even read; other
    # rules make every copy anew, and unmask nothing.
    kept = (target / "one.jsonl").read_text()
    (target / "one.jsonl").write_text("marker\n")
    os.utime(target / "one.jsonl", (1_000_000_000, 1_000_000_000))
    code, log = run(rules, root / "carly", target)
    assert code == 0 and (target / "one.jsonl").read_text() == "marker\n", log
    (target / "one.jsonl").write_text(kept)
    os.utime(target / "one.jsonl", (1_000_000_000, 1_000_000_000))
    rules.write_text(json.dumps({"credentialPatterns": {"invented": "tok_[a-z0-9]{10,}", "other": "before"}, "encodedBlobPattern": "[A-Za-z0-9+/]{129,}"}))
    code, log = run(rules, root / "carly", target)
    assert code == 0 and "1 written, 1 unchanged, 0 not copied" in log, log
    assert "**** **** after" in (target / "one.jsonl").read_text()
    print("ok: unchanged files are skipped under the same rules, all masked again under others")

    # Nesting too deep for the parser, a broken line and an unreadable
    # header fail inside the filter or before it; the old copy stays.
    old = (target / "two.jsonl").read_bytes()
    (source / "two.jsonl").write_text(session("two") + f"{{broken {SECRET}\n")
    (source / "deep.jsonl").write_text(session("deep") + f'{{"{SECRET}":' + "[" * 200_000 + "]" * 200_000 + "}\n")
    (source / "bare.jsonl").write_text(f"{SECRET}\n")
    code, log = run(rules, root / "carly", target)
    assert code == 1 and "0 written, 1 unchanged, 3 not copied" in log, log
    for name in ("two.jsonl: line 3 is not JSON", "deep.jsonl: ", "bare.jsonl: no session header"):
        assert f"not copied: {name}" in log, log
    assert SECRET not in log and "broken" not in log, "the log quotes a file"
    assert (target / "two.jsonl").read_bytes() == old
    assert sorted(p.name for p in target.iterdir() if p.suffix == ".jsonl") == ["old.jsonl", "one.jsonl", "three.jsonl", "two.jsonl"]
    print("ok: a file the filter fails on is named, not copied and not quoted")

    # Under other rules the refused files do not hold the stamp back: the
    # one with an older copy has it masked again, the others have none.
    rules.write_text(json.dumps({"credentialPatterns": {"invented": "tok_[a-z0-9]{10,}", "other": "older words"}, "encodedBlobPattern": "[A-Za-z0-9+/]{129,}"}))
    code, log = run(rules, root / "carly", target)
    assert code == 1 and "3 not copied" in log and (target / ".rules-sha256").exists(), log
    assert (target / "two.jsonl").read_bytes() == old.replace(b"older words", b"****") != old
    code, log = run(rules, root / "carly", target)
    assert code == 1 and "0 written, 1 unchanged, 3 not copied" in log, log
    print("ok: a refused file does not hold the stamp back, and its older copy is masked again")

    # An older copy that cannot be masked again is stale, and does.
    (target / "two.jsonl").write_text(session("two") + "{broken\n")
    rules.write_text(json.dumps({"credentialPatterns": {"invented": "tok_[a-z0-9]{10,}"}, "encodedBlobPattern": "[A-Za-z0-9+/]{129,}"}))
    code, log = run(rules, root / "carly", target)
    assert code == 1 and "older copy not masked again: two.jsonl" in log and not (target / ".rules-sha256").exists(), log
    print("ok: a stale copy leaves no stamp")

    rules.write_text(json.dumps({"credentialPatterns": {}, "encodedBlobPattern": "x", "another": "y"}))
    code, log = run(rules, root / "carly", target)
    assert code == 1 and "unknown kinds of rule" in log, log
    print("ok: an unknown kind of rule stops the run")


main()
