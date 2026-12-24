"""Send throwaway private keys through the agent-session collector.

run.py MASKED MUTANT SOURCE RULES COPY: MASKED and MUTANT are collector configurations
writing to files, SOURCE a source file that must pass unmasked. MASKED must
hide every key case, keep every ordinary text and drop arrays, maps and
bytes under keys of another type; MUTANT must leak the cases marked
`needs_body_shape` and keep such values. COPY, carly-sessions-copy's program,
must mask each case by RULES as the collector does. No key text is printed.
"""

import base64
import collections
import dataclasses
import hashlib
import importlib.util
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
import uuid

BEFORE = "kept words before"
AFTER = "kept words after"
WINDOW = 24
ENDPOINT = "http://127.0.0.1:4318"
BATCH = 100


@dataclasses.dataclass
class Case:
    name: str
    text: str
    # What must not survive; empty for ordinary text, which must come out
    # exactly as sent.
    secret: str = ""
    # A whole BEGIN line without its END is masked to the next unescaped
    # quote or the end of the value, the text after the key included.
    after_kept: bool = True
    needs_body_shape: bool = False


def command(*args):
    return subprocess.run(args, check=True, capture_output=True, text=True).stdout


def ssh_key(directory, name, *args):
    path = directory / name
    command("ssh-keygen", "-q", "-C", "throwaway", "-f", str(path), *args)
    return path.read_text()


def generate(directory):
    """The PEM keys by name: the first group in every form, the second in
    few; and the age identities."""
    pkcs8 = command("openssl", "genrsa", "4096")
    (directory / "pkcs8").write_text(pkcs8)
    every_form = {
        "ed25519": ssh_key(directory, "ed25519", "-t", "ed25519", "-N", ""),
        "rsa4096": ssh_key(directory, "rsa4096", "-t", "rsa", "-b", "4096", "-N", ""),
        "rsa4096-pkcs1": command("openssl", "genrsa", "-traditional", "4096"),
    }
    few_forms = {
        "ed25519-encrypted": ssh_key(directory, "encrypted", "-t", "ed25519", "-N", "passphrase"),
        "rsa4096-pkcs8": pkcs8,
        "rsa4096-pkcs8-encrypted": command(
            "openssl", "rsa", "-in", str(directory / "pkcs8"), "-aes256", "-passout", "pass:throwaway"
        ),
        "ec256": command("openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout"),
        "ec384-pkcs8": command("openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-384"),
        "ec521": command("openssl", "ecparam", "-name", "secp521r1", "-genkey", "-noout"),
        "ec521-pkcs8": command("openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-521"),
        "ed25519-pkcs8": command("openssl", "genpkey", "-algorithm", "ED25519"),
    }
    age = {
        "age-classical": command("age-keygen", "-pq=false"),
        "age-post-quantum": command("age-keygen", "-pq=true"),
    }
    return every_form, few_forms, age


def pem_cuts(text):
    """The ways a PEM or OpenSSH key arrives, as lists of lines."""
    head, *body, foot = text.strip().splitlines()
    label = head.removeprefix("-----BEGIN ").removesuffix("-----")
    colour = label.replace(" KEY", "\x1b[0m KEY")
    cuts = {
        "whole": [head, *body, foot],
        "first line only": [head, body[0]],
        "no first line": [*body, foot],
        "first line cut in front": [head[14:], *body, foot],
        "first line cut before PRIVATE KEY": [head[:16], *body, foot],
        "first line without its last dashes": [head.removesuffix("-----"), *body, foot],
        "spaces in the first line": [f"-----  BEGIN {label.replace(' ', '   ')}  -----", *body, foot],
        "colours in the first line": [f"-----BEGIN \x1b[1;32m{colour}\x1b[0m-----", *body, foot],
        "first body line only": [body[0]],
    }
    if len(body) > 1:
        cuts["cut at the end"] = [head, *body[:-2], body[-2][:40]]
    # Without a start or a header a fragment needs two full lines.
    if len(body) > 4:
        cuts |= {
            "body cut at the end": [*body[:-2], body[-2][:40]],
            "first body line cut in front": [body[0][25:], *body[1:], foot],
            "middle lines only": body[1:4],
            "last lines only": body[-3:],
            "last lines with the END line": [*body[-3:], foot],
        }
    return head, foot, "".join(body), cuts


def each(prefix):
    return lambda lines: "\n".join(prefix(i) + line for i, line in enumerate(lines, 9))


FORMS = {
    "plain": "\n".join,
    "CRLF": "\r\n".join,
    "indented": each(lambda i: "    "),
    "numbered 9:": each(lambda i: f"{i}:"),
    "numbered 9|": each(lambda i: f"{i}|"),
    "numbered with a tab": each(lambda i: f"{i:6}\t"),
    "numbered with an arrow": each(lambda i: f"{i:6}→"),
    "grep with a path": each(lambda i: f"home/some-user/id_key.pem:{i}:"),
    "diff +": each(lambda i: "+"),
    "diff -": each(lambda i: "-"),
    "diff numbered": each(lambda i: f"+{i}|"),
    "quoted >": each(lambda i: "> "),
    "coloured": lambda lines: "\n".join(f"\x1b[32m{line}\x1b[0m" for line in lines),
    "list of strings": lambda lines: ",\n".join(f'  "{line}"' for line in lines),
    "concatenated strings": lambda lines: " +\n".join(f'  "{line}\\n"' for line in lines),
}


def escapings(text):
    once = json.dumps({"text": text})
    return {"": text, ", JSON-escaped": once, ", JSON-escaped twice": json.dumps({"text": once})}


def key_cases(every_form, few_forms, age):
    for key, text in {**every_form, **few_forms}.items():
        head, foot, secret, cuts = pem_cuts(text)
        for cut, lines in cuts.items():
            whole_head = lines[0] == head
            for form, join in FORMS.items():
                if key in few_forms and form != "plain":
                    continue
                for escaping, value in escapings(join([BEFORE, *lines, AFTER])).items():
                    yield Case(
                        f"{key} / {cut} / {form}{escaping}",
                        value,
                        secret,
                        after_kept=not whole_head or lines[-1] == foot,
                        needs_body_shape=not whole_head,
                    )
        # `echo $KEY` unquoted: the start or the header still marks it.
        for cut in ("whole", "no first line", "first line cut in front"):
            yield Case(
                f"{key} / {cut} / joined by spaces",
                " ".join([BEFORE, *cuts[cut], AFTER]),
                secret,
                needs_body_shape=cut != "whole",
            )

    # A PuTTY Ed25519 key's private part: one line of 48 characters.
    putty = base64.b64encode(os.urandom(36)).decode()
    yield Case(
        "putty / private part / plain",
        "\n".join([BEFORE, "Private-Lines: 1", putty, AFTER]),
        putty,
        needs_body_shape=True,
    )

    for key, text in age.items():
        [line] = [line for line in text.splitlines() if line.startswith("AGE-SECRET-KEY-")]
        secret = line.rpartition("-1")[2]
        assert len(secret) == 58, (key, len(secret))
        cuts = {
            "whole": line,
            "lower case": line.lower(),
            "cut at the end": line[:-20],
            "cut to 25 characters": line[:-33],
            "cut in front": line[len("AGE-SECRE") :],
        }
        for cut, kept in cuts.items():
            for form, join in FORMS.items():
                for escaping, value in escapings(join([BEFORE, kept, AFTER])).items():
                    yield Case(
                        f"{key} / {cut} / {form}{escaping}",
                        value,
                        secret.lower() if cut == "lower case" else secret,
                    )


def shape_cases():
    """An invented value of each other rule's shape, in pieces for gitleaks."""
    word = "Xy9Qw8Er7Ty6" + "Ui5Op4As3Df2"
    shapes = {
        "anthropic": "sk-" + "ant-" + word * 4,
        "openai": "sk-" + "proj-" + word * 6,
        "langfuse": "sk-" + "lf-" + "c4a7e1f0-4b2d-" + "4e6f-8a9c-0d1e2f3a4b5c",
        "github": "gh" + "p_" + word * 2,
        "gitlab": "glp" + "at-" + word,
        "npm": "np" + "m_" + (word * 2)[:36],
        "pypi": "pypi-" + "AgEIcHlwaS5vcmc" + word * 3,
        "linear": "lin_" + "api_" + (word * 2)[:40],
        "aws-access-key-id": "AK" + "IA" + "C4N4RYAWSKEYID23".translate(str.maketrans("4", "5")),
        "gcp-api-key": "AI" + "za" + (word * 2)[:35],
        "digitalocean": "do" + "p_v1_" + "0123456789abcdef" * 4,
        "slack": "xo" + "xb-" + word,
        "stripe": "sk" + "_live_" + word * 2,
        "jwt": "ey" + "J" + word + ".ey" + "J" + word + "." + word,
        "bearer": "Bear" + "er " + word * 2,
    }
    for name, value in shapes.items():
        # The prefix alone may stay; its last characters are the secret.
        for escaping, text in escapings(f"{BEFORE}\n{value}\n{AFTER}").items():
            yield Case(f"shape: {name}: / shape{escaping}", text, value[-24:])


def ordinary_cases(directory, age, source):
    def digests(algorithm, count=40):
        return [hashlib.new(algorithm, f"{i}".encode()).digest() for i in range(count)]

    def nix32(digest):
        number = int.from_bytes(digest, "little")
        return "".join(
            "0123456789abcdfghijklmnpqrsvwxyz"[(number >> (5 * i)) & 31]
            for i in reversed(range((len(digest) * 8 + 4) // 5))
        )

    def sri(algorithm):
        return [f"{algorithm}-{base64.b64encode(d).decode()}" for d in digests(algorithm)]

    public = (directory / "ed25519.pub").read_text().split()[:2]
    recipient = re.search(r"age1\w+", age["age-classical"])[0]
    git = [d.hex() for d in digests("sha1")]
    sha256 = [d.hex() for d in digests("sha256")]
    identifiers = [
        f"{first}ControllerAttributeKey{middle}ConfigurationProviderFactory{n}Settings"
        for n, (first, middle) in enumerate([("ClusterService", "Endpoint"), ("Kubernetes", "Horizontal")] * 4)
    ]
    texts = {
        "git hashes": "\n".join(git),
        "git log": "\n".join(f"{h} commit {n}" for n, h in enumerate(git)),
        "sha256 in hex": "\n".join(sha256),
        "sha256 in upper-case hex": "\n".join(h.upper() for h in sha256),
        "sha256sum": "\n".join(f"{h}  modules/home/tools/commands/dev/file{n}" for n, h in enumerate(sha256)),
        "sha512 in hex": "\n".join(d.hex() for d in digests("sha512")),
        "Nix base32 hashes": "\n".join(nix32(d) for d in digests("sha256")),
        "Nix store paths": "\n".join(f"/nix/store/{nix32(d[:20])}-source" for d in digests("sha256")),
        "SRI sha256": "\n".join(sri("sha256")),
        "SRI sha384": "\n".join(sri("sha384")),
        "SRI sha512 in a lock file": ",\n".join(f'  "integrity": "{h}"' for h in sri("sha512")),
        "UUIDs": "\n".join(str(uuid.uuid5(uuid.NAMESPACE_URL, h)) for h in git),
        "public ssh key": f"{' '.join(public)} user@host",
        "public ssh keys, a path after": "\n".join(
            [f"{' '.join(public)} user@host", " ".join(public), "modules/home/users/someone/meta/keys/list"] * 2
        ),
        "age recipient": f"# public key: {recipient}",
        "paths": "\n".join(f"src/application/components/navigation/sidebar/items/level{n}/entry" for n in range(40)),
        "paths with capitals": "\n".join(
            f"/subscriptions/subscriptionId{n}/resourceGroups/group{n}/resourceId{n}/items" for n in range(40)
        ),
        "table of paths": "\n".join(
            f"| {n} | modules/home/tools/commands/dev/item{n}/default.nix | {sha256[n]} |" for n in range(40)
        ),
        "long identifiers": "\n".join(f"  {name} = {name.lower()}({name});" for name in identifiers),
        "source file": source,
        "diff of source": "\n".join("+" + line for line in source.splitlines()),
    }
    for name, text in texts.items():
        for escaping, value in escapings(text).items():
            # The blob net masks these: with the `n` of a JSON-escaped
            # newline before it, a sha512 in hex is a run of 129.
            if name == "sha512 in hex" and escaping:
                continue
            # Under the 64 KiB cut, which would change it.
            assert len(value.encode()) <= 65536, name
            yield Case(f"ordinary: {name}{escaping}", value)


@dataclasses.dataclass
class Run:
    # Each case's five values, by place.
    values: list
    containers: set


def attribute(key, value):
    return {"key": key, "value": {"stringValue": value}}


def wrongly_typed(array, mapping, raw):
    """Values of no scalar type under keys typed as a number or boolean."""
    text = {"stringValue": "wrongly typed"}
    return [
        {"key": array, "value": {"arrayValue": {"values": [text]}}},
        {"key": mapping, "value": {"kvlistValue": {"values": [{"key": "k", "value": text}]}}},
        {"key": raw, "value": {"bytesValue": base64.b64encode(b"wrongly typed").decode()}},
    ]


def post(path, body):
    request = urllib.request.Request(
        ENDPOINT + path, json.dumps(body).encode(), {"Content-Type": "application/json"}
    )
    with urllib.request.urlopen(request, timeout=30) as answer:
        assert answer.status == 200, answer.status


def send(cases):
    now = str(time.time_ns())
    resource = {"attributes": [attribute("service.name", "claude-code")]}
    for first in range(0, len(cases), BATCH):
        batch = list(enumerate(cases))[first : first + BATCH]
        spans = [
            {
                "traceId": f"{n + 1:032x}",
                "spanId": f"{n + 1:016x}",
                "name": "claude_code.tool",
                "kind": 1,
                "startTimeUnixNano": now,
                "endTimeUnixNano": now,
                "attributes": [
                    attribute("full_command", case.text),
                    *wrongly_typed("input_tokens", "output_tokens", "success"),
                ],
                "status": {"code": 2, "message": case.text},
            }
            for n, case in batch
        ]
        records = [
            {
                "timeUnixNano": now,
                "attributes": [
                    attribute("event.name", "user_prompt"),
                    attribute("session.id", str(n)),
                    attribute("prompt", case.text),
                    *wrongly_typed("prompt_length", "event.sequence", None)[:2],
                ],
            }
            for n, case in batch
        ]
        post("/v1/traces", {"resourceSpans": [{"resource": resource, "scopeSpans": [{"spans": spans}]}]})
        post("/v1/logs", {"resourceLogs": [{"resource": resource, "scopeLogs": [{"logRecords": records}]}]})


def strings(item):
    return {a["key"]: a["value"].get("stringValue") for a in item.get("attributes", [])}


def exported(directory):
    """What left the collector: case number to each place's value, and the
    place and key of every attribute that is an array, a map or bytes."""
    values = collections.defaultdict(dict)
    containers = set()

    def note(place, item):
        containers.update(
            (place, a["key"])
            for a in item.get("attributes", [])
            if a["value"].keys() & {"arrayValue", "kvlistValue", "bytesValue"}
        )

    def lines(name):
        path = directory / f"{name}.jsonl"
        # Only whole lines: the exporter may be writing the last one.
        return [json.loads(line) for line in path.read_text().split("\n")[:-1]] if path.exists() else []

    for place, name, key in (
        ("store", "traces-agent-session", "full_command"),
        ("Langfuse", "traces-langfuse", "langfuse.observation.input"),
    ):
        for request in lines(name):
            for resource in request["resourceSpans"]:
                for scope in resource["scopeSpans"]:
                    for span in scope["spans"]:
                        case = int(span["spanId"], 16) - 1
                        values[case][f"{place} attribute"] = strings(span)[key]
                        note(place, span)
                        values[case][f"{place} status"] = span["status"]["message"]
    for request in lines("logs-agent-session"):
        for resource in request["resourceLogs"]:
            for scope in resource["scopeLogs"]:
                for record in scope["logRecords"]:
                    kept = strings(record)
                    note("store event", record)
                    values[int(kept["session.id"])]["store event"] = kept["prompt"]
    return values, containers


def run(config, cases):
    """What left the collector for each case."""
    with tempfile.TemporaryDirectory() as name:
        directory = pathlib.Path(name)
        with open(directory / "log", "w") as log:
            collector = subprocess.Popen(
                ["otelcol-contrib", "--config", config], cwd=directory, stdout=log, stderr=log
            )
            try:
                deadline = time.monotonic() + 60
                while True:
                    try:
                        post("/v1/logs", {"resourceLogs": []})
                        break
                    except (urllib.error.URLError, ConnectionError):
                        if collector.poll() is not None or time.monotonic() > deadline:
                            sys.exit("the collector did not start:\n" + (directory / "log").read_text()[-4000:])
                        time.sleep(0.1)
                started = time.monotonic()
                send(cases)
                sent = time.monotonic() - started
                while True:
                    values, containers = exported(directory)
                    if len(values) == len(cases) and all(len(v) == 5 for v in values.values()):
                        break
                    if time.monotonic() > deadline + 60:
                        sys.exit(f"{len(values)} of {len(cases)} cases left the collector")
                    time.sleep(0.2)
            finally:
                collector.terminate()
                collector.wait()
    print(f"{len(cases)} cases, five values each, sent and masked in {sent:.1f} s")
    return Run([values[n] for n in range(len(cases))], containers)


def fault(case, value):
    if not case.secret:
        return None if value == case.text else "ordinary text changed"
    windows = {case.secret[i : i + WINDOW] for i in range(len(case.secret) - WINDOW + 1)}
    if any(value[i : i + WINDOW] in windows for i in range(len(value) - WINDOW + 1)):
        return f"{WINDOW} characters of the key survive"
    if BEFORE not in value or (case.after_kept and AFTER not in value):
        return "the text beside the key is gone"
    return None


def main():
    masked, mutant, source, rules, copy_module = sys.argv[1:]
    with tempfile.TemporaryDirectory() as name:
        directory = pathlib.Path(name)
        every_form, few_forms, age = generate(directory)
        shapes = list(shape_cases())
        cases = [
            *key_cases(every_form, few_forms, age),
            *shapes,
            *ordinary_cases(directory, age, pathlib.Path(source).read_text()),
        ]

    def judge(result):
        return [{place: fault(case, v) for place, v in kept.items()} for case, kept in zip(cases, result.values)]

    failures = []
    table = collections.defaultdict(lambda: [0, 0])
    masked_run = run(masked, cases)
    for case, found in zip(cases, judge(masked_run)):
        row = table[case.name.split(" / ")[1] if case.secret else "ordinary text"]
        row[1] += 1
        row[0] += not any(found.values())
        failures += [f"{case.name}: {place}: {why}" for place, why in found.items() if why]
    for cut, (passed, total) in table.items():
        print(f"  {cut}: {passed} of {total}")

    spec = importlib.util.spec_from_file_location("carly_sessions_copy", copy_module)
    copy = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(copy)
    names = json.loads(pathlib.Path(rules).read_text())["credentialPatterns"].keys()
    tried = {case.name.split(": ")[1] for case in shapes} | {"private-key", "private-key-body", "age-secret-key"}
    if tried != names:
        failures.append(f"rules without a sample, or samples without a rule: {sorted(tried ^ names)}")
    loaded = copy.load_rules(rules)
    failures += [
        f"carly-sessions-copy masks {case.name} otherwise than the collector"
        for case, kept in zip(cases, masked_run.values)
        if copy.mask_text(loaded, case.text) != kept["store attribute"]
    ]
    print(f"carly-sessions-copy compared with the collector over {len(cases)} cases and {len(names)} rules")

    mutant_run = run(mutant, cases)
    needing = [(case, found) for case, found in zip(cases, judge(mutant_run)) if case.needs_body_shape]
    failures += [
        f"the mutant hides {case.name}: {place}"
        for case, found in needing
        for place, why in found.items()
        if not why
    ]
    print(f"mutant leaks {len(needing)} cases that lack a whole BEGIN line")

    # An array, a map or bytes under a key of another type.
    if masked_run.containers:
        failures.append(f"wrongly typed values kept: {sorted(masked_run.containers)}")
    if not {place for place, _ in mutant_run.containers} >= {"store", "Langfuse", "store event"}:
        failures.append(f"the mutant keeps wrongly typed values only in {sorted(mutant_run.containers)}")
    print(f"mutant keeps wrongly typed values: {sorted(mutant_run.containers)}")

    if failures:
        sys.exit("\n".join([f"FAIL: {len(failures)} values", *failures[:60]]))


if __name__ == "__main__":
    main()
