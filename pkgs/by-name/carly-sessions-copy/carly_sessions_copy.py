"""Copy finished lines of omp session files, credentials masked.

carly-sessions-copy RULES SOURCE TARGET copies SOURCE/*/sessions/*.jsonl into
TARGET. RULES is the telemetry collector's masks as JSON (credentialPatterns
and encodedBlobPattern). No message holds anything of a file but its name.
"""

import datetime
import hashlib
import json
import os
import pathlib
import sys

import re2

MASK = "****"


class Refused(Exception):
    """Why a file is not copied, in words that quote nothing of it."""


class OtherSession(Refused):
    """The target is no copy of this file."""


def load_rules(path):
    rules = json.loads(pathlib.Path(path).read_text())
    if rules.keys() != {"credentialPatterns", "encodedBlobPattern"}:
        sys.exit(f"carly-sessions-copy: unknown kinds of rule: {sorted(rules)}")
    options = re2.Options()
    options.max_mem = 256 << 20
    options.log_errors = False
    credentials = "|".join(f"(?:{p})" for p in rules["credentialPatterns"].values())
    return re2.compile(credentials, options), re2.compile(rules["encodedBlobPattern"], options)


def mask_text(rules, text, is_id=False):
    # Half of a surrogate pair, which a cut emoji leaves, is no UTF-8.
    text = text.encode("utf-16", "surrogatepass").decode("utf-16", "replace")
    credentials, blob = rules
    text = credentials.sub(MASK, text)
    # Some providers' tool-call ids are long enough to look like a blob.
    return text if is_id else blob.sub(MASK, text)


def mask_value(rules, value, key=""):
    if isinstance(value, str):
        return mask_text(rules, value, key == "id" or key.endswith(("Id", "_id")))
    if isinstance(value, list):
        return [mask_value(rules, item, key) for item in value]
    if isinstance(value, dict):
        return {mask_text(rules, k): mask_value(rules, v, k) for k, v in value.items()}
    return value


def session_id(data):
    """The id in the header, which only omp's title line may precede."""
    for line in data.split(b"\n")[:2]:
        try:
            entry = json.loads(line)
        except ValueError:
            return None
        if isinstance(entry, dict) and entry.get("type") == "session":
            return entry.get("id")
    return None


def masked_copy(rules, data):
    """The file's whole lines, masked; what follows the last newline is
    still being written."""
    lines = []
    for number, line in enumerate(data.split(b"\n")[:-1], 1):
        if not line.strip():
            continue
        try:
            entry = json.loads(line)
        except ValueError:
            raise Refused(f"line {number} is not JSON") from None
        entry = mask_value(rules, entry)
        lines.append(json.dumps(entry, ensure_ascii=False, separators=(",", ":")).encode() + b"\n")
    return b"".join(lines)


def copy(rules, source, target):
    """Whether target was written."""
    with open(source, "rb") as file:
        status = os.fstat(file.fileno())
        data = file.read()
    identity = session_id(data)
    if identity is None:
        raise Refused("no session header")
    old = target.read_bytes() if target.exists() else None
    if old is not None and session_id(old) != identity:
        raise OtherSession("the target holds another session")
    new = masked_copy(rules, data)
    if new == old:
        target.chmod(0o600)
        os.utime(target, ns=(status.st_atime_ns, status.st_mtime_ns))
        return False
    # Not named .jsonl, so no reader of the folder takes it for a session.
    temporary = target.with_name(f".{target.name}.tmp")
    temporary.unlink(missing_ok=True)
    try:
        with open(os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as file:
            file.write(new)
        os.utime(temporary, ns=(status.st_atime_ns, status.st_mtime_ns))
        temporary.replace(target)
    finally:
        temporary.unlink(missing_ok=True)
    return True


def main():
    if len(sys.argv) != 4:
        sys.exit("usage: carly-sessions-copy RULES SOURCE TARGET")
    rules = load_rules(sys.argv[1])
    source, target = map(pathlib.Path, sys.argv[2:])
    target.mkdir(parents=True, exist_ok=True)
    target.chmod(0o700)

    def log(message):
        now = datetime.datetime.now(datetime.timezone.utc)
        print(f"{now:%Y-%m-%dT%H:%M:%SZ} carly-sessions-copy {message}", flush=True)

    # The stamp names the rules and program by which every copy of a source
    # file here is masked; without it no copy counts as unchanged.
    stamp = target / ".rules-sha256"
    program = pathlib.Path(__file__).read_bytes()
    wanted = hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes() + program).hexdigest()
    current = stamp.exists() and stamp.read_text() == wanted
    if not current:
        stamp.unlink(missing_ok=True)

    written = unchanged = failed = stale = 0
    for path in sorted(source.glob("*/sessions/*.jsonl")):
        copied = target / path.name
        try:
            if current and copied.exists() and copied.stat().st_mtime_ns == path.stat().st_mtime_ns:
                unchanged += 1
            elif copy(rules, path, copied):
                written += 1
            else:
                unchanged += 1
        except Exception as error:
            # Another exception's text may quote the file.
            why = error if isinstance(error, Refused) else type(error).__name__
            log(f"not copied: {path.name}: {why}")
            failed += 1
            # An older copy stays, masked again from itself by these rules.
            if not current and copied.exists() and not isinstance(error, OtherSession):
                try:
                    copy(rules, copied, copied)
                except Exception:
                    log(f"older copy not masked again: {path.name}")
                    stale += 1
    if not stale and not current:
        stamp.write_text(wanted)
    log(f"{written} written, {unchanged} unchanged, {failed} not copied")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
