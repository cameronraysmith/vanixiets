import json
import re
import subprocess
import sys
import tempfile

KEY_TYPE = re.compile(r"(ssh-rsa|ssh-dss|ssh-ed25519|ecdsa-sha2-nistp[0-9]+|sk-ssh-ed25519@openssh\.com|sk-ecdsa-sha2-nistp256@openssh\.com)\s")
NAME = re.compile(r"[a-z_][a-z0-9_-]*")


def fail(entry, reason):
    sys.exit(f"login-envelope-fingerprints: {entry['host']} {entry['account']}: {reason}: {entry['line']}")


def split_options(entry):
    # authorized_keys(5): options run to the first whitespace outside
    # double quotes, and \" inside quotes is a literal quote.
    line = entry["line"]
    if KEY_TYPE.match(line):
        return [], line
    options, start, quoted, i = [], 0, False, 0
    while i < len(line):
        c = line[i]
        if quoted and c == "\\" and line[i + 1:i + 2] == '"':
            i += 2
            continue
        if c == '"':
            quoted = not quoted
        elif not quoted and c in " \t":
            break
        elif not quoted and c == ",":
            options.append(line[start:i])
            start = i + 1
        i += 1
    if quoted:
        fail(entry, "an option's quote is not closed")
    options.append(line[start:i])
    return [o.split("=", 1)[0].lower() for o in options], line[i:].lstrip()


def row(entry):
    for field in ("host", "account"):
        if not NAME.fullmatch(entry[field]):
            fail(entry, f"{field} is not a plain name")
    options, key = split_options(entry)
    if "cert-authority" in options:
        fail(entry, "a certificate authority line authorizes keys it does not name")
    with tempfile.NamedTemporaryFile("w", suffix=".pub") as f:
        f.write(" ".join(key.split()[:2]) + "\n")
        f.flush()
        run = subprocess.run(["ssh-keygen", "-l", "-E", "sha256", "-f", f.name], capture_output=True, text=True)
    out = run.stdout.split("\n")
    if run.returncode != 0 or len(out) != 2 or out[1] != "":
        sys.stderr.write(run.stderr)
        fail(entry, "ssh-keygen cannot read the key")
    fields = out[0].split()
    fingerprint, key_type = fields[1], fields[-1].strip("()")
    if not fingerprint.startswith("SHA256:"):
        fail(entry, "ssh-keygen gave no SHA256 fingerprint")
    return (entry["host"], entry["account"], key_type, fingerprint, "command" in options, "from" in options)


entries = json.load(open(sys.argv[1]))
if not entries:
    sys.exit("login-envelope-fingerprints: no lines")
rows = sorted(set(row(e) for e in entries))
print(",\n".join(
    f"('{h}', '{a}', '{t}', '{fp}', {str(c).lower()}, {str(s).lower()})"
    for h, a, t, fp, c, s in rows
))
