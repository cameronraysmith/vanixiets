"""Tests of the reader-reencryption programs on scratch trees made here.

Every age key is generated inside the test and every encrypted file is
encrypted here; nothing committed is ciphertext or a real key.
"""

import contextlib
import io
import json
import os
import pwd
import re
import select
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock
from pathlib import Path

import yaml

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import reencrypt_all  # noqa: E402
import replace_keys_and_reencrypt  # noqa: E402

ENC = re.compile(r"ENC\[AES256_GCM,[^\]]*\]")
SOPS = shutil.which("sops")
YAML = 'one: "x"\nlines: |\n  first\n  second\n  third\nplain: dummy-value-123\n'


def run(*args, env=None, stdin=None):
    result = subprocess.run(args, env=env, input=stdin, capture_output=True)
    if result.returncode != 0:
        raise RuntimeError(f"{' '.join(args)}: {result.stderr.decode()}")
    return result.stdout


class Scratch:
    """A directory with throwaway age keys, classical where named so, and a
    tree of sops files below `root`."""

    def __init__(self, post_quantum=(), classical=()):
        self.dir = Path(tempfile.mkdtemp())
        self.root = self.dir / "root"
        self.root.mkdir()
        self.key = {}
        for name in (*post_quantum, *classical):
            self.keygen(name, classical=name in classical)

    def close(self):
        shutil.rmtree(self.dir)

    def keygen(self, name, classical=False):
        file = self.dir / f"{name}.txt"
        file.unlink(missing_ok=True)
        run("age-keygen", "-pq=false" if classical else "-pq", "-o", str(file))
        self.key[name] = run("age-keygen", "-y", str(file)).decode().strip()
        return self.key[name]

    def env(self, *names, path=None):
        identities = self.dir / "identities.txt"
        identities.write_text("".join((self.dir / f"{n}.txt").read_text() for n in names))
        env = {**os.environ, "HOME": str(self.dir), "SOPS_AGE_KEY_FILE": str(identities)}
        for other in ("SOPS_AGE_KEY", "SOPS_AGE_KEY_CMD", "SOPS_AGE_RECIPIENTS"):
            env.pop(other, None)
        if path:
            env["PATH"] = f"{path}:{env['PATH']}"
        return env

    def recipients(self, names):
        return ",".join(self.key[n] for n in names)

    def encrypt_yaml(self, file, readers, text=YAML):
        plain = self.dir / "plain.yaml"
        plain.write_text(text)
        target = self.root / file
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(run(SOPS, "--config", "/dev/null", "encrypt", "--age", self.recipients(readers), str(plain)))

    def encrypt_binary(self, file, readers, content=b"a clan value\n"):
        target = self.root / file
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(
            run(
                SOPS, "--config", "/dev/null", "encrypt", "--age", self.recipients(readers),
                "--filename-override", "secret", "--input-type", "binary", "--output-type", "json",
                stdin=content,
            )
        )  # fmt: skip

    def readers(self, file):
        return reencrypt_all.readers(self.root / file)

    def decrypt(self, file, *names):
        return subprocess.run([SOPS, "decrypt", str(self.root / file)], env=self.env(*names), capture_output=True)

    def table(self, *rows):
        table = self.dir / "table.tsv"
        cell = lambda names: self.recipients(names)  # noqa: E731
        table.write_text(
            "# file\tremoved\tadded\tafterwards\n"
            + "".join(f"{file}\t{cell(remove)}\t{cell(add)}\t{cell(after)}\n" for file, remove, add, after in rows)
        )
        return table

    def reencrypt(self, table, *identities, path=None):
        return subprocess.run(
            [sys.executable, str(HERE / "reencrypt_all.py"), str(table), "--root", str(self.root)],
            env=self.env(*identities, path=path),
            capture_output=True,
            text=True,
        )

    def stub_sops(self, behaviour):
        """A `sops` ahead of the real one on PATH. `behaviour` is Python text
        given `real`, the real program, and `args`; a command it does not
        exit on passes through to the real one."""
        bin_dir = self.dir / "stub"
        bin_dir.mkdir(exist_ok=True)
        stub = bin_dir / "sops"
        stub.write_text(
            f"#!{sys.executable}\n"
            "import json, os, subprocess, sys, tempfile\n"
            "import yaml\n"
            f"real = {SOPS!r}\n"
            "args = sys.argv[1:]\n" + behaviour + "\nos.execv(real, [real, *args])\n"
        )
        stub.chmod(0o755)
        return bin_dir


# `rotate` changes the readers as `sops updatekeys` does, on the same data key.
KEEPS_THE_DATA_KEY = """
if args[0] == 'rotate':
    file = args[-1]
    value = lambda flag: set(args[args.index(flag) + 1].split(',')) if flag in args else set()
    text = open(file).read()
    try:
        document = json.loads(text)
    except json.JSONDecodeError:
        document = yaml.safe_load(text)
    have = [s['recipient'] for s in document['sops']['age']]
    want = [r for r in have if r not in value('--rm-age')] + sorted(value('--add-age'))
    rules = tempfile.NamedTemporaryFile('w', suffix='.yaml', delete=False)
    rules.write('creation_rules:\\n  - path_regex: .*\\n    age: ' + ','.join(want) + '\\n')
    rules.close()
    sys.exit(subprocess.run([real, '--config', rules.name, 'updatekeys', '-y', file]).returncode)
"""

# `rotate` first sets one value to another one.
CHANGES_A_VALUE = """
if args[0] == 'rotate':
    changed = subprocess.run([real, 'set', args[-1], '["one"]', '"y"']).returncode
    if changed != 0:
        sys.exit(changed)
"""

# `decrypt` of a rotated copy prints one byte more than the copy holds.
DECRYPTS_SOMETHING_ELSE = """
if args[0] == 'decrypt' and '.reencrypting' in args[-1]:
    result = subprocess.run([real, *args], capture_output=True)
    sys.stdout.buffer.write(result.stdout + b'!')
    sys.exit(result.returncode)
"""

# `rotate` adds no reader.
ADDS_NOBODY = """
if args[0] == 'rotate' and '--add-age' in args:
    at = args.index('--add-age')
    del args[at : at + 2]
"""


class Reencrypt(unittest.TestCase):
    def setUp(self):
        self.s = Scratch(post_quantum=("p1", "p2"), classical=("c1", "c2", "cx"))
        self.addCleanup(self.s.close)

    def test_readers_are_replaced_and_the_data_key_is_renewed(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1", "c2"])
        s.encrypt_binary("vars/per-machine/m/g/f/secret", ["c1"])
        files = ["secrets/home.yaml", "vars/per-machine/m/g/f/secret"]
        before = {f: (s.root / f).read_text() for f in files}
        plain = {f: s.decrypt(f, "c1").stdout for f in files}
        table = s.table(
            (files[0], ["c1", "c2"], ["p1", "p2"], ["p1", "p2"]),
            (files[1], ["c1"], ["p1"], ["p1"]),
        )
        result = s.reencrypt(table, "c1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("0 were decrypted again", result.stdout)
        self.assertIn("2 can no longer be decrypted with the available identity", result.stdout)
        self.assertEqual(set(s.readers(files[0])), {s.key["p1"], s.key["p2"]})
        self.assertEqual(s.readers(files[1]), [s.key["p1"]])
        for f in files:
            after = (s.root / f).read_text()
            self.assertEqual(len(ENC.findall(after)), len(ENC.findall(before[f])))
            self.assertFalse(set(ENC.findall(after)) & set(ENC.findall(before[f])), f)
            self.assertNotEqual(s.decrypt(f, "c1", "c2").returncode, 0, f)
            self.assertEqual(s.decrypt(f, "p1").stdout, plain[f], f)
        self.assertEqual(s.decrypt(files[0], "p2").stdout, plain[files[0]])
        self.assertEqual(list((s.root / "secrets").glob(".*")), [])

    def test_a_reader_that_stays_compares_the_decrypted_contents(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1", "p1"])
        table = s.table(("secrets/home.yaml", ["c1"], ["p2"], ["p1", "p2"]))
        result = s.reencrypt(table, "p1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("1 were decrypted again and compared byte for byte; 0 can no longer", result.stdout)

        s.encrypt_yaml("secrets/home.yaml", ["c1", "p1"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        result = s.reencrypt(table, "p1", path=s.stub_sops(DECRYPTS_SOMETHING_ELSE))
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("the decrypted contents differ", result.stderr)
        self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)

    def test_a_reader_the_file_already_has_is_not_added_twice(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1", "p1"])
        table = s.table(("secrets/home.yaml", ["c1"], ["p1", "p2"], ["p1", "p2"]))
        result = s.reencrypt(table, "c1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(sorted(s.readers("secrets/home.yaml")), sorted([s.key["p1"], s.key["p2"]]))

    def test_a_reader_to_remove_that_the_file_lacks_stops_the_run(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c2"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        table = s.table(("secrets/home.yaml", ["c1"], ["p1"], ["c2", "p1"]))
        result = s.reencrypt(table, "c2")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("secrets/home.yaml: the table removes", result.stderr)
        self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)

    def test_a_reader_the_table_does_not_account_for_stops_the_run(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1", "c2"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        table = s.table(("secrets/home.yaml", ["c1"], ["p1"], ["p1"]))
        result = s.reencrypt(table, "c1")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("secrets/home.yaml", result.stderr)
        self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)

    def test_a_stopped_run_is_resumed_without_rotating_a_file_twice(self):
        s = self.s
        s.encrypt_yaml("secrets/a.yaml", ["c1"])
        s.encrypt_yaml("secrets/b.yaml", ["cx"])
        s.encrypt_yaml("secrets/c.yaml", ["c1"])
        untouched = (s.root / "secrets/c.yaml").read_bytes()
        table = s.table(
            ("secrets/a.yaml", ["c1"], ["p1"], ["p1"]),
            ("secrets/b.yaml", ["cx"], ["p1"], ["p1"]),
            ("secrets/c.yaml", ["c1"], ["p1"], ["p1"]),
        )
        stopped = s.reencrypt(table, "c1")
        self.assertEqual(stopped.returncode, 1, stopped.stdout)
        self.assertIn("secrets/b.yaml: sops could not decrypt it", stopped.stderr)
        self.assertIn("stopped at file 2 of 3", stopped.stderr)
        self.assertEqual(s.readers("secrets/a.yaml"), [s.key["p1"]])
        self.assertEqual((s.root / "secrets/c.yaml").read_bytes(), untouched)
        done = (s.root / "secrets/a.yaml").read_bytes()

        resumed = s.reencrypt(table, "c1", "cx")
        self.assertEqual(resumed.returncode, 0, resumed.stderr)
        self.assertEqual((s.root / "secrets/a.yaml").read_bytes(), done)
        self.assertIn("2 rotated, 1 already had their readers", resumed.stdout)
        for f in ("secrets/b.yaml", "secrets/c.yaml"):
            self.assertEqual(s.readers(f), [s.key["p1"]])

    def test_a_rotation_that_keeps_the_data_key_is_refused(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        table = s.table(("secrets/home.yaml", ["c1"], ["p1"], ["p1"]))
        result = s.reencrypt(table, "c1", path=s.stub_sops(KEEPS_THE_DATA_KEY))
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("the data key was not renewed", result.stderr)
        self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)

    def test_readers_other_than_the_expected_ones_after_the_call_stop_the_run(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1", "p2"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        table = s.table(("secrets/home.yaml", ["c1"], ["p1"], ["p1", "p2"]))
        result = s.reencrypt(table, "c1", path=s.stub_sops(ADDS_NOBODY))
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("secrets/home.yaml: after sops rotate the readers are", result.stderr)
        self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)

    def test_a_changed_value_is_refused_without_decrypting_the_copy(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        table = s.table(("secrets/home.yaml", ["c1"], ["p1"], ["p1"]))
        result = s.reencrypt(table, "c1", path=s.stub_sops(CHANGES_A_VALUE))
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("1 values do not keep their iv", result.stderr)
        self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)

    def test_ciphertexts_are_compared_as_whole_strings(self):
        # sops rotate keeps a value's iv, so a one-character value's data part
        # is the same after about one renewal in 256; its tag still differs.
        before = "one: ENC[AES256_GCM,data:QQ==,iv:aXY=,tag:b2xk,type:str]\n"
        renewed = "one: ENC[AES256_GCM,data:QQ==,iv:aXY=,tag:bmV3,type:str]\n"
        another = "one: ENC[AES256_GCM,data:Qg==,iv:YXY=,tag:bmV3,type:str]\n"
        self.assertEqual(reencrypt_all.ciphertext_problems(before, renewed), [])
        self.assertIn("1 ciphertexts are unchanged", reencrypt_all.ciphertext_problems(before, before)[0])
        self.assertIn("1 values do not keep their iv", reencrypt_all.ciphertext_problems(before, another)[0])

    def test_a_scratch_copy_left_by_an_interrupted_run_stops_the_next_one(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        left = s.root / "secrets/.home.reencrypting.yaml"
        left.write_bytes(before)
        table = s.table(("secrets/home.yaml", ["c1"], ["p1"], ["p1"]))
        result = s.reencrypt(table, "c1")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("an interrupted run left secrets/.home.reencrypting.yaml", result.stderr)
        self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)
        self.assertTrue(left.exists())
        left.unlink()
        self.assertEqual(s.reencrypt(table, "c1").returncode, 0)

    def test_the_copy_reaches_the_disk_before_it_replaces_the_file(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1"])
        copy = reencrypt_all.scratch_copy(s.root / "secrets/home.yaml")
        events = []
        real_fsync, real_replace = os.fsync, os.replace

        def fsync(descriptor):
            is_copy = copy.exists() and os.path.samestat(os.fstat(descriptor), os.stat(copy))
            events.append("copy flushed" if is_copy else "something else flushed")
            real_fsync(descriptor)

        def replace(source, target):
            events.append("replaced")
            real_replace(source, target)

        with mock.patch.dict(os.environ, s.env("c1")), mock.patch.object(os, "fsync", fsync), mock.patch.object(os, "replace", replace):
            outcome = reencrypt_all.reencrypt(s.root, "secrets/home.yaml", {s.key["c1"]}, {s.key["p1"]}, {s.key["p1"]})
        self.assertEqual(outcome, "kept")
        self.assertEqual(events[:2], ["copy flushed", "replaced"])

    def test_a_table_that_cannot_be_followed_is_refused_before_any_file_is_touched(self):
        s = self.s
        s.encrypt_yaml("secrets/home.yaml", ["c1"])
        before = (s.root / "secrets/home.yaml").read_bytes()
        c1, p1 = s.key["c1"], s.key["p1"]
        table = s.dir / "table.tsv"
        for text, message in (
            (f"secrets/home.yaml\t{c1}\t{p1}\n", "expected 4 tab-separated columns, found 3"),
            (f"../home.yaml\t{c1}\t{p1}\t{p1}\n", "is not a path below the root"),
            (f"{s.root}/secrets/home.yaml\t{c1}\t{p1}\t{p1}\n", "is not a path below the root"),
            (f"secrets/home.yaml\t{c1}\t\t\n", "would be left with no reader"),
            (f"secrets/home.yaml\t{c1}\t{p1}\t{c1},{p1}\n", "include a removed reader or lack an added one"),
            (f"secrets/home.yaml\t{c1}\t{p1}\t{s.key['p2']}\n", "include a removed reader or lack an added one"),
            (f"secrets/home.yaml\t{c1}\t{p1}\t{p1}\n" * 2, "secrets/home.yaml is listed twice"),
        ):
            table.write_text(text)
            result = s.reencrypt(table, "c1")
            self.assertEqual(result.returncode, 2, text[:40] + result.stdout + result.stderr)
            self.assertIn(message, result.stderr)
            self.assertEqual((s.root / "secrets/home.yaml").read_bytes(), before)


# Each call's last argument and the names of the identity variables it was given.
RECORDS_ITS_IDENTITIES = """
with open(os.environ['STUB_LOG'], 'a') as log:
    names = sorted(k for k in os.environ if k.startswith(('SOPS_AGE', 'REENCRYPTION')))
    log.write(json.dumps([args[-1], names, os.environ.get('HOME')]) + '\\n')
"""


class Compare(unittest.TestCase):
    """A committed tree, re-encrypted by reencrypt-all with the identity that
    leaves, with one file written anew as a key-generation step writes it."""

    HOME, VALUE, KEY = "secrets/home.yaml", "vars/per-machine/m/g/f/secret", "sops/secrets/m-age.key/secret"

    def setUp(self):
        s = self.s = Scratch(post_quantum=("recovery", "new"), classical=("operator", "old"))
        self.addCleanup(s.close)
        s.encrypt_yaml(self.HOME, ["operator", "old", "recovery"], text=YAML + "note_unencrypted: in the clear\n")
        s.encrypt_binary(self.VALUE, ["operator", "old", "recovery"])
        s.encrypt_binary(self.KEY, ["operator", "recovery"], content=b"an earlier key\n")
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "-q", "-m", "before")
        self.table = s.table(
            (self.HOME, ["operator", "old"], ["new"], ["recovery", "new"]),
            (self.VALUE, ["operator", "old"], ["new"], ["recovery", "new"]),
            (self.KEY, [], [], ["recovery", "new"]),
        )
        s.encrypt_binary(self.KEY, ["recovery", "new"], content=b"a new key\n")
        result = s.reencrypt(self.table, "operator")
        self.assertEqual(result.returncode, 0, result.stderr)

    def git_env(self):
        return {**self.s.env(), "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"}

    def git(self, *args):
        run("git", "-C", str(self.s.root), *args, env=self.git_env())

    def compare(self, staying="recovery", leaving="operator", extra=(), path=None, log=None):
        env = {**self.git_env(), **self.s.env(leaving, path=path)}
        if staying:
            env["REENCRYPTION_RECOVERY_KEY"] = (self.s.dir / f"{staying}.txt").read_text()
        if log:
            env["STUB_LOG"] = str(log)
        result = subprocess.run(
            [sys.executable, str(HERE / "compare_reencrypted.py"), str(self.table), "--root", str(self.s.root), *extra],
            env=env,
            capture_output=True,
            text=True,
        )
        said = result.stdout + result.stderr
        for private in ("AGE-SECRET-KEY", "dummy-value-123", "in the clear", "a clan value", "a new key"):
            self.assertNotIn(private, said)
        return result

    def set_value(self, place, value):
        run(SOPS, "set", str(self.s.root / self.HOME), place, value, env=self.s.env("recovery"))

    def test_every_file_opens_and_each_rotated_file_holds_what_it_held(self):
        result = self.compare()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("3 files, each decrypted with only the identity of the retained reader: 3 decrypted, 0 failed", result.stdout)
        self.assertIn("2 rotated files compared with their contents at the parent commit: 2 identical, 0 differ", result.stdout)
        self.assertIn("1 newly written files were decrypted but not compared", result.stdout)
        self.assertEqual(result.stderr, "")

    def test_a_changed_unencrypted_value_is_reported_by_file_name_only(self):
        self.set_value('["note_unencrypted"]', '"said otherwise"')
        result = self.compare()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f"differs: {self.HOME}", result.stderr)
        self.assertIn("1 identical, 1 differ", result.stdout)
        self.assertNotIn("said otherwise", result.stdout + result.stderr)

    def test_a_changed_value_is_reported_by_file_name_only(self):
        self.set_value('["plain"]', '"another-value-456"')
        result = self.compare()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f"differs: {self.HOME}", result.stderr)
        self.assertNotIn("another-value-456", result.stdout + result.stderr)

    def test_a_file_whose_integrity_code_does_not_verify_is_not_opened(self):
        home = self.s.root / self.HOME
        home.write_text(home.read_text().replace("in the clear", "tampered with"))
        result = self.compare()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f"could not decrypt: {self.HOME}", result.stderr)
        self.assertIn("2 decrypted, 1 failed", result.stdout)

    def test_a_file_the_staying_reader_does_not_open_is_reported(self):
        self.s.encrypt_binary(self.KEY, ["new"], content=b"a new key\n")
        result = self.compare()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f"could not decrypt: {self.KEY}", result.stderr)

    def test_a_parent_version_the_other_identity_does_not_open_is_reported(self):
        result = self.compare(leaving="new")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f"could not decrypt the parent version: {self.HOME}", result.stderr)
        self.assertIn("0 identical, 0 differ, 2 whose parent version", result.stdout)

    def test_an_identity_that_is_not_a_reader_that_stays_is_refused(self):
        result = self.compare(staying="old")
        self.assertEqual(result.returncode, 2, result.stdout)
        self.assertIn("is not a reader of 3 of the table's 3 files after the re-encryption", result.stderr)
        absent = self.compare(staying=None)
        self.assertEqual(absent.returncode, 2, absent.stdout)
        self.assertIn("REENCRYPTION_RECOVERY_KEY holds 0 age identities", absent.stderr)
        unknown = self.compare(extra=("--parent", "no-such-commit"))
        self.assertEqual(unknown.returncode, 2, unknown.stdout)
        self.assertIn("git knows no commit no-such-commit", unknown.stderr)

    def test_each_identity_reaches_only_its_own_decryptions(self):
        log = self.s.dir / "calls.log"
        result = self.compare(path=self.s.stub_sops(RECORDS_ITS_IDENTITIES), log=log)
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = [json.loads(line) for line in log.read_text().splitlines()]
        current = [c for c in calls if c[0].startswith(str(self.s.root))]
        earlier = [c for c in calls if not c[0].startswith(str(self.s.root))]
        self.assertEqual((len(current), len(earlier)), (3, 2))
        self.assertEqual({tuple(c[1]) for c in current}, {("SOPS_AGE_KEY",)})
        self.assertEqual({tuple(c[1]) for c in earlier}, {("SOPS_AGE_KEY_FILE",)})
        self.assertFalse({c[2] for c in calls} & {str(self.s.dir), os.environ.get("HOME")})


class Apply(unittest.TestCase):
    """A tree as the prepared change leaves it, and the directory of public
    halves as the key-generation steps leave it."""

    def setUp(self):
        s = self.s = Scratch(
            post_quantum=("root", "recovery", "mach-new", "deployer-new", "k3d-new", "home-new"),
            classical=("operator", "mach", "k3d", "stranger"),
        )
        self.addCleanup(s.close)
        k = s.key
        (s.root / ".sops.yaml").write_text(
            "keys:\n"
            f"  - &k3d {k['k3d']}  # the cluster's key\n"
            f"  - &recovery {k['recovery']}\n"
            f"  - &root {k['root']}\n"
            "  - &home pending-home\n"
            f"  - &mach {k['mach']}\n"
            "creation_rules:\n"
            "  - path_regex: secrets/home\\.yaml$\n    key_groups:\n      - age:\n        - *root\n        - *recovery\n        - *home\n"
            "  - path_regex: secrets/k3d\\.yaml$\n    key_groups:\n      - age:\n        - *k3d\n        - *root\n        - *recovery\n"
        )
        registry = s.root / "registry"
        registry.mkdir()
        (registry / "machines.nix").write_text(
            f'{{\n  mach = {{\n    recipient = "{k["mach"]}";\n    type = "mlkem768-x25519";\n  }};\n'
            f'  retired = "the earlier key {k["mach"]}";\n}}\n'
        )
        (registry / "operator.nix").write_text(
            f'{{\n  k3d.recipient = "{k["k3d"]}";\n  home = {{\n    recipient = "pending-home";\n  }};\n}}\n'
        )
        for kind, name, key in (("machines", "mach", "mach"), ("users", "deployer", "deployer-new")):
            file = s.root / "sops" / kind / name / "key.json"
            file.parent.mkdir(parents=True)
            file.write_text(json.dumps([{"publickey": k[key], "type": "age"}], indent=2) + "\n")
        s.encrypt_yaml("secrets/home.yaml", ["operator", "root", "recovery"])
        s.encrypt_yaml("secrets/k3d.yaml", ["k3d", "operator", "root", "recovery"])
        s.encrypt_binary("vars/per-machine/mach/gen/file/secret", ["mach", "operator", "root", "recovery"])
        s.encrypt_binary("sops/secrets/mach-age.key/secret", ["operator", "root", "recovery", "deployer-new"])
        s.encrypt_binary("secrets/bridge/home.enc", ["operator", "root", "recovery", "mach"])
        self.plan = s.dir / "plan.json"
        self.plan.write_text(
            json.dumps(
                {
                    "keys": [
                        {
                            "name": "mach",
                            "old": k["mach"],
                            "anchor": True,
                            "keyJson": "sops/machines/mach/key.json",
                            "registry": "registry/machines.nix",
                            "stored": "sops/secrets/mach-age.key/secret",
                            "storedReaders": ["root", "recovery", "deployer"],
                        },
                        {"name": "k3d", "old": k["k3d"], "anchor": True, "registry": "registry/operator.nix"},
                        {
                            "name": "home",
                            "old": None,
                            "anchor": True,
                            "registry": "registry/operator.nix",
                            "stored": "secrets/bridge/home.enc",
                            "storedReaders": ["root", "recovery", "mach"],
                        },
                    ],
                    "retired": [k["operator"]],
                    "gains": [{"file": "secrets/home.yaml", "inPlaceOf": k["operator"], "keys": ["home"]}],
                }
            )
        )
        self.pub = s.dir / "pub"
        self.pub.mkdir()
        self.new = {"mach": "mach-new", "k3d": "k3d-new", "home": "home-new"}

    def publish(self, name):
        (self.pub / name).write_text(f"Public key: {self.s.key[self.new[name]]}\n")

    def generate(self):
        """What the key-generation steps leave: each public half, then the
        private halves the repository stores, to their readers."""
        s = self.s
        for name in self.new:
            self.publish(name)
        time.sleep(0.01)
        s.encrypt_binary("sops/secrets/mach-age.key/secret", ["root", "recovery", "deployer-new"])
        s.encrypt_binary("secrets/bridge/home.enc", ["root", "recovery", "mach-new"])

    def apply(self):
        return subprocess.run(
            [sys.executable, str(HERE / "apply_public_halves.py"), str(self.pub), "--root", str(self.s.root), "--plan", str(self.plan)],
            capture_output=True,
            text=True,
        )  # fmt: skip

    def snapshot(self):
        return {p.relative_to(self.s.root).as_posix(): p.read_bytes() for p in sorted(self.s.root.rglob("*")) if p.is_file()}

    def assert_refused(self, message):
        before = self.snapshot()
        result = self.apply()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(message, result.stderr)
        self.assertEqual(self.snapshot(), before)
        self.assertFalse((self.pub / "table.tsv").exists())
        return result

    def test_public_halves_reach_every_place_and_the_table_plans_every_file(self):
        s, k = self.s, self.s.key
        self.generate()
        before = self.snapshot()
        result = self.apply()
        self.assertEqual(result.returncode, 0, result.stderr)
        after = self.snapshot()
        changed = sorted(f for f in after if after[f] != before[f])
        self.assertEqual(
            changed,
            [
                ".sops.yaml",
                "registry/machines.nix",
                "registry/operator.nix",
                "sops/machines/mach/key.json",
            ],
        )
        # Only recipients changed: putting the earlier ones back gives the files as they were.
        for f in changed:
            text = after[f].decode()
            for name, new in self.new.items():
                text = text.replace(k[new], "pending-home" if name == "home" else k[name])
            self.assertEqual(text, before[f].decode(), f)
        self.assertIn(f"the earlier key {k['mach']}", after["registry/machines.nix"].decode())

        rows = {
            line.split("\t")[0]: [set(filter(None, c.split(","))) for c in line.split("\t")[1:]]
            for line in (self.pub / "table.tsv").read_text().splitlines()
            if not line.startswith("#")
        }
        both = {k["root"], k["recovery"]}
        self.assertEqual(
            rows,
            {
                "secrets/home.yaml": [{k["operator"]}, {k["home-new"]}, both | {k["home-new"]}],
                "secrets/k3d.yaml": [{k["k3d"], k["operator"]}, {k["k3d-new"]}, both | {k["k3d-new"]}],
                "vars/per-machine/mach/gen/file/secret": [{k["mach"], k["operator"]}, {k["mach-new"]}, both | {k["mach-new"]}],
                "sops/secrets/mach-age.key/secret": [set(), set(), both | {k["deployer-new"]}],
                "secrets/bridge/home.enc": [set(), set(), both | {k["mach-new"]}],
            },
        )
        replaced = (self.pub / "replacements.tsv").read_text()
        self.assertIn(f"{k['operator']}\t{k['home-new']}\tsecrets/home.yaml\n", replaced)
        self.assertIn(f"{k['operator']}\t\t\n", replaced)

        rotated = s.reencrypt(self.pub / "table.tsv", "operator")
        self.assertEqual(rotated.returncode, 0, rotated.stderr)
        self.assertIn("3 rotated, 2 already had their readers", rotated.stdout)
        for f in rows:
            self.assertTrue(all(r.startswith("age1pq1") for r in s.readers(f)), f)
        self.assertEqual(s.decrypt("secrets/home.yaml", "home-new").returncode, 0)

    def test_a_second_run_changes_nothing(self):
        self.generate()
        self.assertEqual(self.apply().returncode, 0)
        before = self.snapshot()
        table = (self.pub / "table.tsv").read_text()
        again = self.apply()
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(self.snapshot(), before)
        self.assertEqual((self.pub / "table.tsv").read_text(), table)

    def test_a_key_without_a_public_half_is_refused(self):
        self.generate()
        (self.pub / "mach").unlink()
        self.assert_refused("has no public half for mach")

    def test_a_step_that_stopped_is_refused(self):
        self.generate()
        (self.pub / "mach.new").write_text(f"Public key: {self.s.key['mach-new']}\n")
        self.assert_refused("holds mach.new: a key-generation step stopped before storing that key's private half")

    def test_a_directory_that_is_not_the_procedures_is_refused(self):
        self.generate()
        (self.pub / "stranger").write_text(f"Public key: {self.s.keygen('other')}\n")
        self.assert_refused("holds stranger, which no key of the plan is named after")

    def test_a_public_half_whose_private_half_was_not_stored_is_refused(self):
        for name in self.new:
            self.publish(name)
        time.sleep(0.01)
        self.s.encrypt_binary("secrets/bridge/home.enc", ["root", "recovery", "mach-new"])
        self.assert_refused("sops/secrets/mach-age.key/secret does not have exactly the readers root, recovery, deployer")

    def test_a_public_half_newer_than_the_stored_private_half_is_refused(self):
        self.generate()
        time.sleep(0.01)
        self.publish("home")
        self.assert_refused("secrets/bridge/home.enc was written before")

    def test_a_private_key_in_place_of_a_public_half_is_refused(self):
        self.generate()
        identity = (self.s.dir / "k3d-new.txt").read_text()
        (self.pub / "k3d").write_text(identity)
        result = self.assert_refused("holds a private key")
        secret = next(line for line in identity.splitlines() if line.startswith("AGE-SECRET-KEY"))
        self.assertNotIn(secret, result.stderr + result.stdout)

    def test_a_classical_public_half_is_refused(self):
        self.generate()
        (self.pub / "k3d").write_text(f"Public key: {self.s.key['stranger']}\n")
        self.assert_refused("is not a post-quantum age recipient")

    def test_a_file_that_would_keep_a_classical_reader_is_refused(self):
        self.s.encrypt_binary("vars/shared/gen/file/secret", ["stranger", "operator", "root"])
        self.generate()
        self.assert_refused("vars/shared/gen/file/secret would keep the reader")

    def test_a_place_that_holds_another_recipient_is_refused(self):
        self.generate()
        key_json = self.s.root / "sops/machines/mach/key.json"
        key_json.write_text(key_json.read_text().replace(self.s.key["mach"], self.s.key["stranger"]))
        self.assert_refused("sops/machines/mach/key.json: publickey must contain either")

    def test_a_stored_private_half_that_is_absent_is_refused(self):
        self.generate()
        (self.s.root / "sops/secrets/mach-age.key/secret").unlink()
        self.assert_refused("sops/secrets/mach-age.key/secret, which is to hold the private half of mach, does not exist")

    def test_two_keys_with_the_same_public_half_are_refused(self):
        self.generate()
        (self.pub / "k3d").write_text((self.pub / "home").read_text())
        self.assert_refused("home, k3d have the same public half")

    def test_a_file_that_names_two_recipients_is_refused(self):
        self.generate()
        with open(self.pub / "k3d", "a") as file:
            file.write(f"Public key: {self.s.keygen('other')}\n")
        self.assert_refused("k3d names 2 recipients, not exactly one")

    def test_one_recipient_under_two_anchors_is_refused(self):
        self.generate()
        rules = self.s.root / ".sops.yaml"
        rules.write_text(rules.read_text().replace("creation_rules:", f"  - &twin {self.s.key['k3d-new']}\ncreation_rules:"))
        self.assert_refused(".sops.yaml would list")

    def test_a_gain_whose_file_cannot_take_it_is_refused(self):
        self.generate()
        self.s.encrypt_yaml("secrets/home.yaml", ["root", "recovery"])
        self.assert_refused("secrets/home.yaml has neither the reader")
        (self.s.root / "secrets/home.yaml").unlink()
        self.assert_refused("the plan gives secrets/home.yaml new readers, and no such encrypted file exists")

    def test_a_scratch_file_left_by_an_interrupted_run_is_refused(self):
        self.generate()
        (self.s.root / "sops/machines/mach/.key.json.applying").write_text("[]\n")
        self.assert_refused("scratch file beside sops/machines/mach/key.json")


STEPS = [name for name, _ in replace_keys_and_reencrypt.STEPS]
PROMPT = b"press return (it is not shown): "
# Nothing a run prints may hold one of these.
PRIVATE = ("AGE-SECRET-KEY", "dummy-value-123", "in the clear", "a clan value", "not a key")
LAUNCH = (
    "import sys\n"
    "sys.path.insert(0, sys.argv[1])\n"
    "import replace_keys_and_reencrypt as driver\n"
    "exec(sys.argv[2])\n"
    "sys.exit(driver.main(sys.argv[3:]))\n"
)


def at_a_terminal(command, env, answers=()):
    """Runs `command` with a new pseudo-terminal as its controlling terminal
    and its standard streams, and types the next of `answers` each time the
    recovery-key prompt shows. Returns the exit status and all the terminal
    showed."""
    master, slave = os.openpty()
    pid = os.fork()
    if pid == 0:
        try:
            os.close(master)
            os.login_tty(slave)
            os.execve(command[0], command, env)
        finally:
            os._exit(127)
    os.close(slave)
    shown, answers, asked, status = b"", list(answers), 0, None
    deadline = time.monotonic() + 300
    while True:
        chunk = b""
        if select.select([master], [], [], 0.05)[0]:
            try:
                chunk = os.read(master, 65536)
            except OSError:
                chunk = b""
        shown += chunk
        if shown.count(PROMPT) > asked:
            asked += 1
            os.write(master, answers.pop(0) if answers else b"\n")
        if status is None:
            done, raw = os.waitpid(pid, os.WNOHANG)
            if done:
                status = os.waitstatus_to_exitcode(raw)
            elif time.monotonic() > deadline:
                os.kill(pid, 9)
                os.waitpid(pid, 0)
                status = "timeout"
        elif not chunk:
            break
    os.close(master)
    return status, shown.decode(errors="replace")


def stop_before(step):
    """The run ends, as a kill ends it, when it reaches the step of that index."""
    return f"driver.STEPS[{step}] = (driver.STEPS[{step}][0], lambda run: __import__('os')._exit(70))"


def stop_when(function, condition):
    """The run ends, as a kill ends it, when `function` of the program is called with `condition` true of its arguments."""
    return (
        f"real = driver.{function}\n"
        "def stopping(*a):\n"
        f"    if {condition}:\n"
        "        __import__('os')._exit(70)\n"
        "    return real(*a)\n"
        f"driver.{function} = stopping\n"
    )


# The second `rotate` fails as sops fails, with a message of its own.
FAILS_THE_SECOND_ROTATION = """
if args[0] == 'rotate':
    count = os.environ['STUB_LOG']
    seen = len(open(count).read()) if os.path.exists(count) else 0
    open(count, 'a').write('x')
    if seen == 1:
        sys.stderr.write('the disk is full\\n')
        sys.exit(3)
"""

# `unset` first sets another value to another one.
UNSET_CHANGES_A_VALUE = """
if args[0] == 'unset':
    changed = subprocess.run([real, 'set', args[1], '["one"]', '"y"']).returncode
    if changed != 0:
        sys.exit(changed)
"""

# Every `encrypt` fails as sops fails when it has no plugin for a reader.
FAILS_TO_ENCRYPT = """
if 'encrypt' in args:
    sys.stderr.write('no plugin for that reader\\n')
    sys.exit(3)
"""


class Prepared(Scratch):
    """A committed tree as the prepared change leaves it. It has a machine that
    is running and one that is switched off, the home key both hold, a key kept
    outside the repository, and a key made elsewhere. The public half of the
    key made elsewhere is already in the directory of public halves. `second`
    adds another running machine; as "unreadable", its stored key is one the
    leaving identity does not open."""

    HOME, K3D = "secrets/home.yaml", "secrets/k3d.yaml"
    RUN1, OFF1 = "vars/per-machine/run1/g/f/secret", "vars/per-machine/off1/g/f/secret"
    RUN2, RUN2_KEY = "vars/per-machine/run2/g/f/secret", "sops/secrets/run2-age.key/secret"
    RUN1_KEY, OFF1_KEY, BRIDGE = "sops/secrets/run1-age.key/secret", "sops/secrets/off1-age.key/secret", "secrets/bridge/home.enc"

    def __init__(self, leaf=False, second=None):
        super().__init__(
            post_quantum=("root", "recovery", "deployer", "machome", "other"),
            classical=("operator", "run1", "run2", "off1", "k3d", "stranger"),
        )
        k, root = self.key, self.root
        self.running = ["run1"] + ["run2"] * bool(second)
        machines = [*self.running, "off1"]
        self.rotated = [self.HOME, self.K3D, self.OFF1, *(f"vars/per-machine/{m}/g/f/secret" for m in self.running)]
        (root / ".sops.yaml").write_text(
            "keys:\n"
            f"  - &root {k['root']}\n"
            f"  - &recovery {k['recovery']}\n"
            + "".join(f"  - &{m} {k[m]}\n" for m in machines)
            + f"  - &k3d {k['k3d']}\n"
            "  - &bridge pending-bridge\n"
            "  - &machome pending-machome\n"
            "creation_rules:\n"
            "  - path_regex: secrets/.*$\n    key_groups:\n      - age:\n        - *root\n        - *recovery\n"
        )
        (root / "registry").mkdir()
        (root / "registry/machines.nix").write_text(
            "{\n" + "".join(f'  {m}.recipient = "{k[m]}";\n' for m in machines) + "}\n"
        )
        (root / "registry/operator.nix").write_text(
            f'{{\n  k3d.recipient = "{k["k3d"]}";\n  bridge.recipient = "pending-bridge";\n'
            '  machome.recipient = "pending-machome";\n}\n'
        )
        for kind, name in (*(("machines", m) for m in machines), ("users", "deployer")):
            file = root / "sops" / kind / name / "key.json"
            file.parent.mkdir(parents=True)
            file.write_text(json.dumps([{"publickey": k[name], "type": "age"}], indent=2) + "\n")
        text = YAML + "note_unencrypted: in the clear\n" + "old-leaf: dummy-value-123\n" * leaf
        self.encrypt_yaml(self.HOME, ["operator", "root", "recovery"], text=text)
        self.encrypt_yaml(self.K3D, ["k3d", "operator", "root", "recovery"])
        self.encrypt_binary(self.OFF1, ["off1", "operator", "root", "recovery"])
        self.encrypt_binary(self.OFF1_KEY, ["operator", "root", "recovery"], content=(self.dir / "off1.txt").read_bytes())
        for m in self.running:
            opens = "stranger" if (m, second) == ("run2", "unreadable") else "operator"
            self.encrypt_binary(f"vars/per-machine/{m}/g/f/secret", [m, "operator", "root", "recovery"])
            self.encrypt_binary(
                f"sops/secrets/{m}-age.key/secret", [opens, "root", "recovery", "deployer"], content=(self.dir / f"{m}.txt").read_bytes()
            )
        self.encrypt_binary(self.BRIDGE, ["operator", "root", "recovery", *machines], content=(self.dir / "operator.txt").read_bytes())
        self.plain = {f: self.decrypt(f, "operator").stdout for f in self.rotated}
        self.git("init", "-q")
        self.commit("the prepared change")
        self.expect = self.head()
        self.plan = self.dir / "plan.json"
        machine = lambda name, **more: {  # noqa: E731
            "name": name,
            "old": k[name],
            "anchor": True,
            "keyJson": f"sops/machines/{name}/key.json",
            "registry": "registry/machines.nix",
            "stored": f"sops/secrets/{name}-age.key/secret",
            **more,
        }
        self.plan.write_text(
            json.dumps(
                {
                    "keys": [
                        *(machine(m, keepsEarlier=True, storedReaders=["root", "recovery", "deployer"]) for m in self.running),
                        machine("off1", storedReaders=["root", "recovery"]),
                        {
                            "name": "bridge",
                            "old": None,
                            "anchor": True,
                            "registry": "registry/operator.nix",
                            "stored": self.BRIDGE,
                            "storedReaders": ["root", "recovery", *machines],
                        },
                        {
                            "name": "k3d",
                            "old": k["k3d"],
                            "anchor": True,
                            "registry": "registry/operator.nix",
                            "outside": ["k3d: gh secret set < {file}"],
                        },
                        {"name": "machome", "old": None, "anchor": True, "registry": "registry/operator.nix"},
                    ],
                    "retired": [k["operator"]],
                    "gains": [{"file": self.HOME, "inPlaceOf": k["operator"], "keys": ["bridge", "machome"]}],
                    "mustLack": {"leaf": "old-leaf", "files": [self.HOME]},
                    "afterwards": ["An agent session then checks the result."],
                }
            )
        )
        tools = self.dir / "tools"
        tools.mkdir()
        (tools / "pbcopy").write_text(
            f"#!{sys.executable}\nimport os, sys\nsys.stdin.read()\nopen(os.environ['PBCOPY_LOG'], 'a').write('cleared\\n')\n"
        )
        # Time Machine's tool: a path is left out once it or a directory above it has been marked.
        self.left_out = self.dir / "left-out-of-backups"
        (tools / "tmutil").write_text(
            f"#!/bin/sh\nmarks='{self.left_out}'\n"
            'if [ "$1" = addexclusion ]; then printf \'%s\\n\' "$2" >> "$marks"; fi\n'
            'if [ "$1" = isexcluded ]; then\n'
            "  found='[Included]'\n"
            '  if [ -f "$marks" ]; then\n'
            '    while IFS= read -r marked; do\n'
            '      case "$2" in "$marked"|"$marked"/*) found=\'[Excluded]\' ;; esac\n'
            '    done < "$marks"\n'
            "  fi\n"
            '  printf \'%s  %s\\n\' "$found" "$2"\n'
            "fi\n"
        )
        for tool in tools.iterdir():
            tool.chmod(0o755)
        self.state = self.dir / "state"
        self.pub, self.private = self.state / "public", self.state / "private"
        self.made = self.make_directory()
        (self.pub / "machome").write_text(f"Public key: {k['machome']}\n")

    def make_directory(self):
        """The directory as the program's own `--make-directory` makes it, which needs no key."""
        printed = io.StringIO()
        with mock.patch.dict(os.environ, {"PATH": f"{self.dir / 'tools'}:{os.environ['PATH']}"}), contextlib.redirect_stdout(printed):
            status = replace_keys_and_reencrypt.main(["--make-directory", str(self.state)])
        if status != 0:
            raise RuntimeError(f"--make-directory exited {status}")
        return printed.getvalue()

    def git_env(self):
        return {**self.env(), "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"}

    def git(self, *args):
        return run("git", "-C", str(self.root), *args, env=self.git_env())

    def commit(self, message, *how):
        self.git("add", "-A")
        self.git("-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "-q", *how, "-m", message)

    def head(self):
        return self.git("rev-parse", "HEAD").decode().strip()

    def identity(self, name):
        return next(l for l in (self.dir / f"{name}.txt").read_text().splitlines() if l.startswith("AGE-SECRET-KEY")) + "\n"

    def arguments(self):
        return ["--expect", self.expect, str(self.state), "--root", str(self.root), "--plan", str(self.plan)]

    def drive(self, patch="", answers=None, identity="operator", stub=None, log=None, more=None):
        """A run of the program at a terminal with the leaving identity in
        reach, as `with-operator-key` gives it."""
        path = f"{self.dir / 'tools'}" + (f":{stub}" if stub else "")
        env = {**self.git_env(), **self.env(identity, path=path), "PBCOPY_LOG": str(self.dir / "pbcopy.log"), **(more or {})}
        if log:
            env["STUB_LOG"] = str(log)
        command = [sys.executable, "-c", LAUNCH, str(HERE), patch, *self.arguments()]
        answers = [self.identity("recovery")] if answers is None else answers
        status, shown = at_a_terminal(command, env, [a.encode() for a in answers])
        for private in PRIVATE:
            if private in shown:
                raise AssertionError(f"the run showed {private!r}:\n{shown}")
        return status, shown

    def cleared(self):
        log = self.dir / "pbcopy.log"
        return len(log.read_text().splitlines()) if log.exists() else 0

    def half(self, name):
        return re.search(r"age1[0-9a-z]+", (self.pub / name).read_text()).group(0)

    def held(self, file):
        """The public halves of the identities a stored file holds, in order."""
        return run("age-keygen", "-y", stdin=self.decrypt(file, "recovery").stdout).decode().split()

    def everything(self):
        found = {}
        for base in (self.root, self.pub, self.private):
            for path in sorted(base.rglob("*")) if base.exists() else ():
                if path.is_file() and ".git" not in path.relative_to(base).parts:
                    found[str(path.relative_to(self.dir))] = path.read_bytes()
        return found


class Replace(unittest.TestCase):
    def prepared(self, **how):
        p = Prepared(**how)
        self.addCleanup(p.close)
        return p

    def assert_finished(self, p):
        """The tree, the public halves and the private directory as one whole run leaves them."""
        k = p.key
        machines = [*p.running, "off1"]
        names = [*machines, "bridge", "k3d", "machome"]
        self.assertEqual({f.name for f in p.pub.iterdir()}, {*names, "table.tsv", "replacements.tsv"})
        new = {name: p.half(name) for name in names}
        self.assertEqual(new["machome"], k["machome"])
        self.assertEqual(len(set(new.values())), len(names))
        stays = {k["root"], k["recovery"]}
        readers = {
            p.HOME: stays | {new["bridge"], new["machome"]},
            p.K3D: stays | {new["k3d"]},
            p.OFF1: stays | {new["off1"]},
            p.OFF1_KEY: stays,
            p.BRIDGE: stays | {new[m] for m in machines},
        }
        for m in p.running:
            readers[f"vars/per-machine/{m}/g/f/secret"] = stays | {new[m]}
            readers[f"sops/secrets/{m}-age.key/secret"] = stays | {k["deployer"]}
        for file, expected in readers.items():
            self.assertEqual(sorted(p.readers(file)), sorted(expected), file)
        for file in p.rotated:
            self.assertEqual(p.decrypt(file, "recovery").stdout, p.plain[file], file)
            self.assertNotEqual(p.decrypt(file, "operator").returncode, 0, file)
        for m in p.running:
            self.assertEqual(p.held(f"sops/secrets/{m}-age.key/secret"), [new[m], k[m]])
        self.assertEqual(p.held(p.OFF1_KEY), [new["off1"]])
        self.assertEqual(p.held(p.BRIDGE), [new["bridge"]])
        places = (p.root / ".sops.yaml").read_text() + (p.root / "registry/machines.nix").read_text()
        places += (p.root / "registry/operator.nix").read_text()
        for name, recipient in new.items():
            self.assertEqual(places.count(recipient), 2, name)
        for name in (*machines, "k3d"):
            self.assertNotIn(k[name], places)
        for name in machines:
            self.assertEqual(json.loads((p.root / f"sops/machines/{name}/key.json").read_text())[0]["publickey"], new[name])
        self.assertEqual([f for f in p.root.rglob(".*") if f.is_file() and ".git" not in f.parts], [p.root / ".sops.yaml"])
        self.assertEqual(stat.S_IMODE(p.private.stat().st_mode), 0o700)
        self.assertEqual([f.name for f in p.private.iterdir()], ["k3d"])
        self.assertEqual(stat.S_IMODE((p.private / "k3d").stat().st_mode), 0o600)
        self.assertEqual(run("age-keygen", "-y", str(p.private / "k3d")).decode().strip(), new["k3d"])

    def test_one_run_makes_the_keys_reencrypts_and_compares(self):
        p = self.prepared()
        # A whole key file is pasted: two comment lines, one of them about 2,000 characters, then the identity.
        status, shown = p.drive(answers=[(p.dir / "recovery.txt").read_text()])
        self.assertEqual(status, 0, shown)
        for number, name in enumerate(STEPS, 1):
            self.assertIn(f"step {number} of {len(STEPS)}: {name}", shown)
            self.assertIn(f"ok {name}: ", shown)
        self.assert_finished(p)
        self.assertTrue(p.private.exists())
        self.assertIn("7 files, each decrypted with only the identity of the retained reader: 7 decrypted, 0 failed", shown)
        self.assertIn("4 rotated files compared with their contents at the parent commit: 4 identical, 0 differ", shown)
        self.assertIn("3 newly written files were decrypted but not compared", shown)
        self.assertIn("3 of 3 stored keys are the ones their public halves belong to", shown)
        self.assertIn("every step is done and the comparison passed", shown)
        self.assertIn(f"k3d: gh secret set < {p.private / 'k3d'}", shown)
        self.assertIn(f"rm -rf {p.private}", shown)
        self.assertIn(f"{p.private} still holds the private halves of k3d, the only copies", shown)
        self.assertIn("Do these acts and that `rm -rf` straight away, before any copy of your home that you make by hand", shown)
        self.assertIn("An agent session then checks the result.", shown)
        self.assertLess(shown.index("ok comparison"), shown.index("gh secret set"))

    def test_a_stop_between_any_two_steps_is_resumed_to_the_same_end(self):
        left_to_make = {1: 4, 2: 3, 3: 2, 4: 1}
        for step in range(1, len(STEPS)):
            with self.subTest(stopped_before=STEPS[step]):
                p = self.prepared()
                status, shown = p.drive(patch=stop_before(step), answers=[])
                self.assertEqual(status, 70, shown)
                self.assertIn(f"ok {STEPS[step - 1]}: ", shown)
                self.assertNotIn("Paste the recovery key", shown)
                status, shown = p.drive()
                self.assertEqual(status, 0, shown)
                self.assert_finished(p)
                self.assertEqual(shown.count(": made;"), left_to_make.get(step, 0), shown)
                if step > 5:
                    self.assertIn("ok public halves: already done", shown)
                if step > 6:
                    self.assertIn("ok re-encryption: already done", shown)

    def test_a_key_whose_private_half_is_stored_is_never_made_again(self):
        p = self.prepared()
        status, shown = p.drive(patch=stop_when("publish", "a[1] == 'off1'"), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertFalse((p.pub / "off1").exists())
        self.assertEqual(sorted(p.readers(p.OFF1_KEY)), sorted([p.key["root"], p.key["recovery"]]))
        stored, public = (p.root / p.OFF1_KEY).read_bytes(), (p.pub / "off1.new").read_bytes()

        status, shown = p.drive(patch=stop_when("publish", "a[1] == 'k3d'"), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertIn("off1: its private half was already in", shown)
        self.assertEqual((p.root / p.OFF1_KEY).read_bytes(), stored)
        self.assertEqual((p.pub / "off1").read_bytes(), public)
        self.assertFalse((p.pub / "k3d").exists())
        kept = (p.private / "k3d").read_bytes()

        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("k3d: its private half was already in", shown)
        self.assertEqual((p.private / "k3d").read_bytes(), kept)
        self.assertEqual((p.root / p.OFF1_KEY).read_bytes(), stored)
        self.assert_finished(p)

    def test_a_public_half_whose_private_half_was_never_stored_is_dropped(self):
        p = self.prepared()
        before = (p.root / p.OFF1_KEY).read_bytes()
        status, shown = p.drive(patch=stop_when("rename", "str(a[1]).endswith('off1-age.key/secret')"), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertEqual((p.root / p.OFF1_KEY).read_bytes(), before)
        never_stored = (p.pub / "off1.new").read_text()
        scratch = p.root / "sops/secrets/off1-age.key/.secret.storing"
        self.assertTrue(scratch.exists())

        status, shown = p.drive(answers=[])
        self.assertEqual(status, 1, shown)
        self.assertIn("an interrupted run left sops/secrets/off1-age.key/.secret.storing", shown)
        self.assertIn("rm sops/secrets/off1-age.key/.secret.storing", shown)
        scratch.unlink()

        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("off1: made;", shown)
        self.assertNotEqual((p.pub / "off1").read_text(), never_stored)
        self.assert_finished(p)

    def test_a_stop_in_the_re_encryption_names_sops_message_and_is_resumed(self):
        p = self.prepared()
        called_by = "/a/store/path/bin/replace-keys-and-reencrypt"
        status, shown = p.drive(
            stub=p.stub_sops(FAILS_THE_SECOND_ROTATION),
            log=p.dir / "rotations",
            answers=[],
            more={"READER_REENCRYPTION_INVOKED_AS": called_by},
        )
        self.assertEqual(status, 1, shown)
        self.assertIn("sops rotate failed: the disk is full", shown)
        self.assertIn("stopped at step 7, re-encryption", shown)
        self.assertIn(f"The same command resumes: with-operator-key {called_by} --expect {p.expect} {p.state} --root", shown)
        self.assertNotIn("Paste the recovery key", shown)
        done = (p.root / p.HOME).read_bytes()
        self.assertNotIn(p.key["operator"], p.readers(p.HOME))
        self.assertIn(p.key["operator"], p.readers(p.K3D))

        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("ok re-encryption: ran: 3 of 7 files rotated in this run", shown)
        self.assertEqual((p.root / p.HOME).read_bytes(), done)
        self.assert_finished(p)

    def test_a_file_that_does_not_hold_what_it_held_stops_at_the_comparison(self):
        p = self.prepared()
        place = '["note_unencrypted"]'
        run(SOPS, "set", str(p.root / p.HOME), place, '"not a key"', env=p.env("operator"))
        status, shown = p.drive()
        self.assertEqual(status, 1, shown)
        self.assertIn("3 identical, 1 differ", shown)
        self.assertIn(f"compare-reencrypted: differs: {p.HOME}", shown)
        self.assertIn("stopped at step 9, comparison", shown)
        self.assertIn("Do not commit this tree", shown)
        self.assertNotIn("every step is done", shown)

        run(SOPS, "set", str(p.root / p.HOME), place, '"in the clear"', env=p.env("recovery"))
        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assert_finished(p)

    def test_a_stored_file_that_does_not_hold_its_public_halfs_key_fails_the_comparison(self):
        p = self.prepared()
        status, shown = p.drive(patch=stop_before(8), answers=[])
        self.assertEqual(status, 70, shown)
        p.encrypt_binary(p.OFF1_KEY, ["root", "recovery"], content=(p.dir / "other.txt").read_bytes())
        status, shown = p.drive()
        self.assertEqual(status, 1, shown)
        self.assertIn(f"does not hold the key its public half belongs to: {p.OFF1_KEY}", shown)
        self.assertIn("2 of 3 stored keys are the ones their public halves belong to", shown)
        self.assertIn("stopped at step 9, comparison", shown)

    def test_files_rotated_before_the_table_was_written_again_are_still_compared(self):
        p = self.prepared()
        status, shown = p.drive(patch=stop_before(7), answers=[])
        self.assertEqual(status, 70, shown)
        (p.pub / "table.tsv").unlink()
        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("ok public halves: ran: ", shown)
        self.assertIn("4 rotated files compared with their contents at the parent commit: 4 identical, 0 differ", shown)
        self.assert_finished(p)

    def test_a_finished_tree_is_left_as_it_is_and_compared_again(self):
        p = self.prepared()
        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        before = p.everything()
        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertEqual(p.everything(), before)
        for name in STEPS[1:5]:
            self.assertIn(f"ok {name}: 0 made, 0 given their final name, 1 already done", shown)
        self.assertIn("ok public halves: already done", shown)
        self.assertIn("ok re-encryption: already done", shown)
        self.assertEqual(shown.count("Paste the recovery key"), 1)
        self.assertIn("4 identical, 0 differ", shown)
        self.assertIn(f"note: {p.private} still holds the private half of k3d", shown)
        self.assertIn(f"rm -rf {p.private}", shown)

    def test_a_stop_between_two_running_machines_keys_is_resumed_to_the_same_end(self):
        p = self.prepared(second=True)
        status, shown = p.drive(patch=stop_when("write_unfinished", "a[1] == 'run2'"), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertIn("run1: made;", shown)
        first = p.half("run1")
        self.assertEqual(p.held(p.RUN1_KEY), [first, p.key["run1"]])
        self.assertFalse((p.pub / "run2").exists() or (p.pub / "run2.new").exists())
        self.assertIn(p.key["operator"], p.readers(p.RUN2_KEY))
        stored = (p.root / p.RUN1_KEY).read_bytes()

        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("run1: already done", shown)
        self.assertIn("run2: made;", shown)
        self.assertIn("ok new keys stored ahead of the earlier key: 1 made, 0 given their final name, 1 already done", shown)
        self.assertEqual((p.root / p.RUN1_KEY).read_bytes(), stored)
        self.assertEqual(p.half("run1"), first)
        self.assert_finished(p)

    def test_a_kill_while_the_public_halves_are_written_is_resumed_to_the_same_end(self):
        p = self.prepared()
        status, shown = p.drive(patch=stop_when("os.replace", "str(a[1]).endswith('registry/operator.nix')"), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertIn("step 6 of 9: public halves", shown)
        self.assertNotIn("ok public halves", shown)
        scratch = p.root / "registry/.operator.nix.applying"
        self.assertTrue(scratch.exists())
        self.assertIn(p.half("run1"), (p.root / "registry/machines.nix").read_text())
        self.assertIn("pending-bridge", (p.root / "registry/operator.nix").read_text())
        self.assertFalse((p.pub / "table.tsv").exists())

        self.assert_refused(p, "an interrupted run left registry/.operator.nix.applying")
        scratch.unlink()

        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("ok public halves: ran: ", shown)
        self.assert_finished(p)

    def test_a_key_kept_outside_whose_private_file_is_gone_stops_the_run(self):
        p = self.prepared()
        status, shown = p.drive(patch=stop_before(5), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertTrue((p.pub / "k3d").exists())
        shutil.rmtree(p.private)
        shown = self.assert_refused(p, f"{p.pub / 'k3d'} is there and {p.private / 'k3d'} is not")
        self.assertIn("the re-encryption is finished and this command has nothing left to do", shown)
        self.assertIn("that key is lost", shown)
        self.assertRegex(shown, rf"rm -f [^`]*{re.escape(str(p.pub / 'k3d'))} ")

        (p.pub / "k3d").unlink()
        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("k3d: made;", shown)
        self.assert_finished(p)

    def test_a_scratch_file_among_the_private_halves_is_refused(self):
        p = self.prepared()
        status, shown = p.drive(patch=stop_when("rename", "str(a[1]).endswith('private/k3d')"), answers=[])
        self.assertEqual(status, 70, shown)
        scratch = p.private / ".k3d.storing"
        self.assertTrue(scratch.exists())
        self.assertFalse((p.private / "k3d").exists() or (p.pub / "k3d").exists())
        shown = self.assert_refused(p, f"an interrupted run left {scratch}")
        self.assertIn(f"rm {scratch}", shown)
        scratch.unlink()

        status, shown = p.drive()
        self.assertEqual(status, 0, shown)
        self.assertIn("k3d: made;", shown)
        self.assert_finished(p)

    def test_an_interruption_at_the_prompt_still_clears_the_clipboard(self):
        p = self.prepared()
        status, shown = p.drive(answers=["\x03"])
        self.assertEqual(status, 1, shown)
        self.assertIn("interrupted at step 9, comparison", shown)
        self.assertNotIn("every step is done", shown)
        self.assertEqual(p.cleared(), 1)

    def test_a_directory_a_killed_wrapper_left_is_named_and_kept(self):
        p = self.prepared()
        temporary = p.dir / "tmp"
        left, own = temporary / "with-sops-identity.left01", temporary / "with-sops-identity.own002"
        left.mkdir(parents=True)
        own.mkdir()
        shutil.copy(p.dir / "operator.txt", own / "operator.txt")
        more = {"TMPDIR": str(temporary), "SOPS_AGE_KEY_FILE": str(own / "operator.txt")}
        status, shown = p.drive(patch=stop_before(1), answers=[], more=more)
        self.assertEqual(status, 70, shown)
        self.assertIn(f"rm -rf {left}", shown)
        self.assertNotIn(str(own), shown)
        self.assertTrue(left.is_dir())

    def test_the_default_directory_is_in_the_accounts_home_whatever_HOME_says(self):
        with mock.patch.dict(os.environ, {"HOME": "/elsewhere"}):
            found = replace_keys_and_reencrypt.default_directory()
        self.assertEqual(found, Path(pwd.getpwuid(os.getuid()).pw_dir) / ".local/state/vanixiets-reencryption")

    def test_the_recovery_key_is_asked_for_at_the_comparison_and_reaches_only_its_processes(self):
        p = self.prepared()
        log = p.dir / "calls.log"
        answers = ["not a key\n", p.identity("stranger"), p.identity("recovery")]
        status, shown = p.drive(answers=answers, stub=p.stub_sops(RECORDS_ITS_IDENTITIES), log=log)
        self.assertEqual(status, 0, shown)
        self.assertLess(shown.index("ok leftover files"), shown.index("Paste the recovery key"))
        self.assertEqual(shown.count("Paste the recovery key"), 3)
        self.assertIn("what was pasted holds 0 age identities", shown)
        self.assertIn("it is not the recovery key", shown)
        self.assertEqual(p.cleared(), 3)
        self.assertEqual(shown.count("the clipboard is cleared"), 3)
        calls = [json.loads(line) for line in log.read_text().splitlines()]
        self.assertFalse([c for c in calls if any(n.startswith("REENCRYPTION") for n in c[1])])
        first = next(i for i, c in enumerate(calls) if "SOPS_AGE_KEY" in c[1])
        with_it = calls[first:]
        self.assertFalse([c for c in calls[:first] if "rotate" not in c[0] and c[1] != ["SOPS_AGE_KEY_FILE"]])
        current = [c for c in with_it if c[0].startswith(str(p.root))]
        earlier = [c for c in with_it if not c[0].startswith(str(p.root))]
        self.assertEqual((len(current), len(earlier)), (10, 4))
        self.assertEqual({tuple(c[1]) for c in current}, {("SOPS_AGE_KEY",)})
        self.assertEqual({tuple(c[1]) for c in earlier}, {("SOPS_AGE_KEY_FILE",)})
        self.assert_finished(p)

    def test_a_key_made_elsewhere_without_its_public_half_is_refused(self):
        p = self.prepared()
        (p.pub / "machome").unlink()
        self.assert_refused(p, "has no public half for machome")

    def test_a_key_made_elsewhere_that_was_never_stored_is_refused(self):
        p = self.prepared()
        (p.pub / "machome.new").write_text("Public key: x\n")
        self.assert_refused(p, "holds a `.new` file for machome")

    def test_a_file_of_another_kind_among_the_public_halves_is_refused(self):
        p = self.prepared()
        (p.pub / "notes").write_text("x\n")
        self.assert_refused(p, "holds notes, which no key of the plan is named after")

    def test_public_halves_another_account_can_write_are_refused(self):
        p = self.prepared()
        p.pub.chmod(0o777)
        self.assert_refused(p, "another account can write to it")

    def test_make_directory_makes_the_directories_for_this_account_alone(self):
        p = self.prepared()
        if sys.platform == "darwin":
            self.assertEqual(p.left_out.read_text().splitlines(), [str(p.state)])
            self.assertIn(f"{p.state}: marked as left out of Time Machine", p.made)
        else:
            # Time Machine is macOS's: elsewhere nothing is marked, and the program says so.
            self.assertFalse(p.left_out.exists())
            self.assertIn("not macOS: there is no Time Machine to leave it out of", p.made)
        p.state.chmod(0o755)
        p.private.chmod(0o755)
        before = p.everything()
        p.make_directory()
        for folder in (p.state, p.pub, p.private):
            self.assertEqual(stat.S_IMODE(folder.stat().st_mode), 0o700, folder)
        self.assertEqual(p.everything(), before)
        status, shown = p.drive(patch=stop_before(1), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertIn("ok start checks", shown)

    def test_a_missing_directory_names_the_command_that_makes_it(self):
        p = self.prepared()
        shutil.rmtree(p.state)
        shown = self.assert_refused(p, f"{p.state} is not a directory")
        self.assertIn(f"replace-keys-and-reencrypt --make-directory {p.state}", shown)
        self.assertFalse(p.state.exists())

    @unittest.skipUnless(sys.platform == "darwin", "Time Machine is macOS's: on Linux the program asks nothing about backups")
    def test_a_directory_time_machine_would_copy_is_refused(self):
        p = self.prepared()
        p.left_out.unlink()
        shown = self.assert_refused(p, f"{p.state} is not marked as left out of Time Machine")
        self.assertIn(f"replace-keys-and-reencrypt --make-directory {p.state}", shown)
        p.make_directory()
        status, shown = p.drive(patch=stop_before(1), answers=[])
        self.assertEqual(status, 70, shown)
        self.assertIn("ok start checks", shown)

    def test_a_scratch_file_left_in_the_tree_is_refused(self):
        p = self.prepared()
        (p.root / "secrets/.home.reencrypting.yaml").write_text("x\n")
        self.assert_refused(p, "an interrupted run left secrets/.home.reencrypting.yaml")

    def test_a_commit_that_is_not_the_prepared_change_is_refused(self):
        p = self.prepared()
        text = (p.root / ".sops.yaml").read_text()
        (p.root / ".sops.yaml").write_text(text.replace(p.key["run1"], p.key["stranger"]))
        p.commit("something on top")
        p.expect = p.head()
        self.assert_refused(p, "is not the prepared change")

    def test_a_change_of_another_kind_in_the_working_copy_is_refused(self):
        p = self.prepared()
        (p.root / "notes.txt").write_text("x\n")
        self.assert_refused(p, "changes this procedure does not make: notes.txt")

    def test_a_leaf_that_was_to_be_gone_is_refused(self):
        self.assert_refused(self.prepared(leaf=True), "the entry old-leaf must be removed from the encrypted files before the re-encryption")

    def test_an_identity_that_does_not_open_the_stored_keys_is_refused(self):
        self.assert_refused(self.prepared(), f"no available identity can decrypt {Prepared.RUN1_KEY}", identity="stranger")

    def test_a_commit_other_than_the_expected_one_is_refused(self):
        p = self.prepared()
        p.commit("the same files, on top", "--allow-empty")
        self.assert_refused(p, f"is {p.head()}, not {p.expect}, which this run was told to expect")

    def test_an_identity_that_opens_only_the_first_stored_key_is_refused(self):
        self.assert_refused(self.prepared(second="unreadable"), f"no available identity can decrypt {Prepared.RUN2_KEY}")

    def test_readers_sops_cannot_encrypt_to_are_refused(self):
        p = self.prepared()
        self.assert_refused(p, "sops cannot encrypt to the 3 readers the plan lists", stub=p.stub_sops(FAILS_TO_ENCRYPT))

    def test_a_run_without_a_terminal_is_refused(self):
        p = self.prepared()
        before = p.everything()
        result = self.without_a_terminal(p, p.arguments())
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("standard input or standard error is not a terminal", result.stderr)
        self.assertEqual(p.everything(), before)

    def test_a_run_told_no_commit_to_expect_is_a_usage_error(self):
        p = self.prepared()
        rest = p.arguments()[2:]
        for arguments in (rest, ["--expect", p.expect[:7], *rest], ["--expect", "HEAD", *rest]):
            result = self.without_a_terminal(p, arguments)
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertIn("--expect COMMIT", result.stderr)

    def without_a_terminal(self, p, arguments):
        return subprocess.run(
            [sys.executable, str(HERE / "replace_keys_and_reencrypt.py"), *arguments],
            env={**p.git_env(), **p.env("operator")},
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
        )

    def assert_refused(self, p, message, identity="operator", stub=None):
        before, private = p.everything(), p.private.exists()
        status, shown = p.drive(identity=identity, answers=[], stub=stub)
        self.assertEqual(status, 1, shown)
        self.assertIn("stopped at step 1, start checks", shown)
        self.assertIn(message, shown)
        self.assertIn("nothing was changed", shown)
        self.assertNotIn("step 2 of", shown)
        self.assertEqual(p.everything(), before)
        self.assertEqual(p.private.exists(), private)
        return shown


class MachineTree(Scratch):
    """A prepared change for replacing running machines' keys, m1 and m2.
    Each stored file holds the machine's post-quantum identity and a classical
    one and is read by the root, the recovery key and a home key. Each of m1
    and m2 reads a var of its own, and they share one. The commit under the
    working copy joins the prepared change with another one. `installed` and
    `installed2` stand for the machines' installed key files, written through a
    stand-in for sudo, or for ssh. The stand-in for ssh logs the login and the
    command it is given and runs the command here."""

    STORED, OWN = "sops/secrets/m1-age.key/secret", "vars/per-machine/m1/g/f/secret"
    SHARED, OTHER = "vars/shared/s/f/secret", "vars/per-machine/m2/g/f/secret"
    STORED2 = "sops/secrets/m2-age.key/secret"

    def __init__(self):
        super().__init__(post_quantum=("root", "recovery", "home", "m1", "m2"), classical=("m1old", "m2old"))
        k, root = self.key, self.root
        (root / ".sops.yaml").write_text(
            f"keys:\n  - &root {k['root']}\n  - &recovery {k['recovery']}\n  - &home {k['home']}\n"
            "creation_rules:\n  - path_regex: secrets/.*$\n    key_groups:\n      - age:\n        - *root\n        - *recovery\n"
        )
        (root / "registry").mkdir()
        (root / "registry/machines.nix").write_text("{\n" + "".join(f'  {m}.recipient = "{k[m]}";\n' for m in ("m1", "m2")) + "}\n")
        for m in ("m1", "m2"):
            file = root / "sops/machines" / m / "key.json"
            file.parent.mkdir(parents=True)
            file.write_text(json.dumps([{"publickey": k[m], "type": "age"}], indent=2) + "\n")
        self.held = (self.dir / "m1.txt").read_text() + (self.dir / "m1old.txt").read_text()
        self.held2 = (self.dir / "m2.txt").read_text() + (self.dir / "m2old.txt").read_text()
        self.encrypt_binary(self.STORED, ["root", "recovery", "home"], content=self.held.encode())
        self.encrypt_binary(self.STORED2, ["root", "recovery", "home"], content=self.held2.encode())
        self.encrypt_binary(self.OWN, ["m1", "root", "recovery"])
        self.encrypt_binary(self.SHARED, ["m1", "m2", "root", "recovery"], content=b"a shared value\n")
        self.encrypt_binary(self.OTHER, ["m2", "root", "recovery"])
        self.encrypt_yaml("secrets/shared.yaml", ["root", "recovery"])
        self.plain = {f: self.decrypt(f, "m1").stdout for f in (self.OWN, self.SHARED)}
        self.plain[self.OTHER] = self.decrypt(self.OTHER, "m2").stdout
        self.git("init", "-q")
        self.commit("the prepared change")
        self.expect = self.head()
        (root / "another.txt").write_text("another change\n")
        self.commit("the join")
        self.plan = self.dir / "plan.json"
        self.plan.write_text(
            json.dumps(
                {
                    "keys": [
                        {
                            "name": m,
                            "old": k[f"{m}old"],
                            "keyJson": f"sops/machines/{m}/key.json",
                            "registry": "registry/machines.nix",
                            "stored": stored,
                            "keepsEarlier": True,
                            "storedReaders": ["root", "recovery"],
                        }
                        for m, stored in (("m1", self.STORED), ("m2", self.STORED2))
                    ],
                    "retired": [],
                    "gains": [],
                }
            )
        )
        self.installed = self.dir / "installed" / "key.txt"
        self.installed.parent.mkdir(mode=0o700)
        self.installed.write_text(self.held)
        self.installed.chmod(0o600)
        self.installed2 = self.dir / "installed2" / "key.txt"
        self.installed2.parent.mkdir(mode=0o700)
        self.installed2.write_text(self.held2)
        self.installed2.chmod(0o600)
        tools = self.dir / "tools"
        tools.mkdir()
        (tools / "sudo").write_text('#!/bin/sh\n[ "$1" = -n ] && shift\nexec "$@"\n')
        self.ssh_log = self.dir / "ssh.log"
        (tools / "ssh").write_text(f"#!/bin/sh\nprintf '%s\\t%s\\n' \"$1\" \"$2\" >> '{self.ssh_log}'\nexec /bin/sh -c \"$2\"\n")
        self.left_out = self.dir / "left-out-of-backups"
        (tools / "tmutil").write_text(
            f"#!/bin/sh\nif [ \"$1\" = addexclusion ]; then printf '%s\\n' \"$2\" >> '{self.left_out}'; fi\n"
            f"if [ \"$1\" = isexcluded ]; then\n  found='[Included]'\n  if [ -f '{self.left_out}' ]; then\n"
            "    while IFS= read -r marked; do\n"
            "      case \"$2\" in \"$marked\"|\"$marked\"/*) found='[Excluded]' ;; esac\n"
            f"    done < '{self.left_out}'\n  fi\n  printf '%s  %s\\n' \"$found\" \"$2\"\nfi\n"
        )
        for tool in tools.iterdir():
            tool.chmod(0o755)
        self.state = self.dir / "state"
        self.pub = self.state / "public"
        self.state2 = self.dir / "state2"
        with mock.patch.dict(os.environ, {"PATH": f"{tools}:{os.environ['PATH']}"}), contextlib.redirect_stdout(io.StringIO()):
            for state in (self.state, self.state2):
                if replace_keys_and_reencrypt.main(["--make-directory", str(state)]) != 0:
                    raise RuntimeError("--make-directory failed")

    def git_env(self):
        return {**self.env(), "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1"}

    def git(self, *args):
        return run("git", "-C", str(self.root), *args, env=self.git_env())

    def commit(self, message):
        self.git("add", "-A")
        self.git("-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit", "-q", "-m", message)

    def head(self):
        return self.git("rev-parse", "HEAD").decode().strip()

    def drive(self, expect=None, held=None, identity=(), stub=None, patch="", log=None, remote=None, machine="m1"):
        """A run for `machine` with `held` piped in as `sudo cat` pipes its
        installed key file, and `identity` as the caller's own."""
        state, installed, own = (self.state, self.installed, self.held) if machine == "m1" else (self.state2, self.installed2, self.held2)
        path = f"{self.dir / 'tools'}" + (f":{stub}" if stub else "")
        env = {**self.git_env(), **self.env(*identity, path=path)}
        if log:
            env["STUB_LOG"] = str(log)
        command = [
            sys.executable, "-c", LAUNCH, str(HERE), patch, "--machine-key", machine, "--expect", expect or self.expect,
            str(state), "--root", str(self.root), "--plan", str(self.plan), "--installed", str(installed),
        ]  # fmt: skip
        command += ["--install-over-ssh", remote] if remote else []
        piped = (own if held is None else held).encode()
        result = subprocess.run(command, input=piped, env=env, capture_output=True)
        shown = result.stdout.decode(errors="replace") + result.stderr.decode(errors="replace")
        for private in ("AGE-SECRET-KEY", "a clan value", "a shared value"):
            if private in shown:
                raise AssertionError(f"the run showed {private!r}:\n{shown}")
        return result.returncode, shown

    def half(self, machine="m1"):
        return re.search(r"age1[0-9a-z]+", ((self.pub if machine == "m1" else self.state2 / "public") / machine).read_text()).group(0)

    def halves(self, data):
        return run("age-keygen", "-y", stdin=data).decode().split()

    def everything(self):
        found = {"installed": self.installed.read_bytes()}
        for base in (self.root, self.pub):
            for path in sorted(base.rglob("*")):
                if path.is_file() and ".git" not in path.relative_to(base).parts:
                    found[str(path.relative_to(self.dir))] = path.read_bytes()
        return found


STOPS_BEFORE_THE_PUBLIC_HALVES = "driver.MACHINE_STEPS[2] = (driver.MACHINE_STEPS[2][0], lambda run: __import__('os')._exit(70))"

# Each decrypt and rotate says whether its environment holds the caller's key file.
NOTES_THE_IDENTITY_SOURCE = """
if args[0] in ('decrypt', 'rotate'):
    open(os.environ['STUB_LOG'], 'a').write(('caller' if 'SOPS_AGE_KEY_FILE' in os.environ else 'piped') + '\\n')
"""


class MachineKey(unittest.TestCase):
    def tree(self):
        t = MachineTree()
        self.addCleanup(t.close)
        return t

    def assert_replaced(self, t):
        k, new = t.key, t.half()
        self.assertTrue(new.startswith("age1pq1"))
        self.assertEqual(sorted(t.readers(t.STORED)), sorted([k["root"], k["recovery"]]))
        self.assertEqual(t.halves(t.decrypt(t.STORED, "recovery").stdout), [new, k["m1"]])
        self.assertEqual(sorted(t.readers(t.OWN)), sorted([new, k["root"], k["recovery"]]))
        self.assertEqual(sorted(t.readers(t.SHARED)), sorted([new, k["m2"], k["root"], k["recovery"]]))
        for file in (t.OWN, t.SHARED):
            self.assertEqual(t.decrypt(file, "recovery").stdout, t.plain[file], file)
            self.assertNotEqual(t.decrypt(file, "m1").returncode, 0, file)
        self.assertEqual(json.loads((t.root / "sops/machines/m1/key.json").read_text())[0]["publickey"], new)
        self.assertIn(f'm1.recipient = "{new}";', (t.root / "registry/machines.nix").read_text())
        self.assertEqual(t.halves(t.installed.read_bytes()), [new, k["m1"]])
        self.assertEqual(stat.S_IMODE(t.installed.stat().st_mode), 0o400)
        self.assertEqual([f for f in t.root.rglob(".*") if f.is_file() and ".git" not in f.parts], [t.root / ".sops.yaml"])

    def test_one_run_replaces_the_key_reencrypts_compares_and_installs(self):
        t = self.tree()
        other = (t.root / t.OTHER).read_bytes()
        status, shown = t.drive()
        self.assertEqual(status, 0, shown)
        for number, (name, _) in enumerate(replace_keys_and_reencrypt.MACHINE_STEPS, 1):
            self.assertIn(f"step {number} of 7: {name}", shown)
            self.assertIn(f"ok {name}: ", shown)
        self.assertIn("2 of 2 rotated files opened with the new key alone, 2 identical", shown)
        self.assertIn("just activate --main", shown)
        self.assert_replaced(t)
        self.assertEqual((t.root / t.OTHER).read_bytes(), other)
        # A second run, with the root key in reach, finds every step done.
        before = t.everything()
        status, shown = t.drive(held=t.installed.read_text(), identity=("root",))
        self.assertEqual(status, 0, shown)
        self.assertIn("ok installed key: already done", shown)
        self.assertEqual(t.everything(), before)

    def assert_refused(self, t, message, **how):
        before = t.everything()
        status, shown = t.drive(**how)
        self.assertEqual(status, 1, shown)
        self.assertIn("stopped at step 1, start checks", shown)
        self.assertIn(message, shown)
        self.assertEqual(t.everything(), before)

    def test_a_piped_key_that_is_not_the_machines_is_refused(self):
        t = self.tree()
        self.assert_refused(t, "standard input holds no identity of m1's current key", held=(t.dir / "recovery.txt").read_text())

    def test_a_commit_that_is_not_under_the_working_copy_is_refused(self):
        t = self.tree()
        later = t.git("-c", "user.name=test", "-c", "user.email=test@example.invalid", "commit-tree", "HEAD^{tree}", "-p", "HEAD", "-m", "later")
        later = later.decode().strip()
        self.assert_refused(t, "is neither the commit under the working copy", expect=later)

    def test_a_join_that_changes_a_file_this_run_writes_is_refused(self):
        t = self.tree()
        registry = t.root / "registry/machines.nix"
        registry.write_text("# another change\n" + registry.read_text())
        t.commit("another change to a file this run writes")
        self.assert_refused(t, "differs from")

    def test_a_commit_that_holds_a_replaced_key_is_refused(self):
        t = self.tree()
        status, shown = t.drive()
        self.assertEqual(status, 0, shown)
        t.commit("the replacement")
        self.assert_refused(t, "already has the readers", expect=t.head(), held=t.installed.read_text())

    def test_the_sops_processes_hold_the_piped_key_alone(self):
        t = self.tree()
        log = t.dir / "sources.log"
        status, shown = t.drive(identity=("recovery",), stub=t.stub_sops(NOTES_THE_IDENTITY_SOURCE), log=log)
        self.assertEqual(status, 0, shown)
        seen = log.read_text().split()
        self.assertTrue(seen)
        self.assertEqual(set(seen), {"piped"})

    def test_a_file_that_does_not_hold_what_it_held_stops_before_the_installed_key(self):
        t = self.tree()
        t.encrypt_binary(t.OWN, ["m1", "root", "recovery"], content=b"another value\n")
        status, shown = t.drive()
        self.assertEqual(status, 1, shown)
        self.assertIn("stopped at step 6, comparison", shown)
        self.assertIn(f"differs: {t.OWN}", shown)
        self.assertEqual(t.installed.read_text(), t.held)

    def test_a_run_stopped_after_the_key_is_stored_resumes_without_making_it_again(self):
        t = self.tree()
        status, shown = t.drive(patch=STOPS_BEFORE_THE_PUBLIC_HALVES)
        self.assertEqual(status, 70, shown)
        stored = (t.root / t.STORED).read_bytes()
        status, shown = t.drive()
        self.assertEqual(status, 1, shown)
        self.assertIn("Run the same command under with-root-key", shown)
        self.assertEqual(t.installed.read_text(), t.held)
        status, shown = t.drive(identity=("root",))
        self.assertEqual(status, 0, shown)
        self.assertEqual((t.root / t.STORED).read_bytes(), stored)
        self.assert_replaced(t)

    def test_a_remote_run_reads_and_writes_the_installed_key_over_ssh(self):
        t = self.tree()
        status, shown = t.drive(remote="cameron@m1.example")
        self.assertEqual(status, 0, shown)
        self.assert_replaced(t)
        logged = t.ssh_log.read_text() if t.ssh_log.exists() else ""
        calls = [line.split("\t") for line in logged.splitlines()]
        self.assertGreaterEqual(len(calls), 3)
        for login, command in calls:
            self.assertEqual(login, "cameron@m1.example")
            self.assertTrue(command.startswith("sudo -n "), command)
        self.assertIn(f"cameron@m1.example:{t.installed} holds the new key first", shown)

    def test_a_key_file_without_the_current_key_is_left_alone(self):
        t = self.tree()
        other = (t.dir / "recovery.txt").read_text()
        t.installed.write_text(other)
        status, shown = t.drive()
        self.assertEqual(status, 1, shown)
        self.assertIn("stopped at step 7, installed key", shown)
        self.assertIn("does not hold m1's current key", shown)
        self.assertEqual(t.installed.read_text(), other)

    def test_a_second_machine_is_replaced_on_the_same_tree_with_the_same_commit(self):
        t = self.tree()
        k = t.key
        status, shown = t.drive()
        self.assertEqual(status, 0, shown)
        first = {f: (t.root / f).read_bytes() for f in (t.OWN, t.SHARED, t.STORED)}
        self.assertNotEqual(t.git("show", f"{t.expect}:{t.SHARED}"), first[t.SHARED])
        status, shown = t.drive(machine="m2")
        self.assertEqual(status, 0, shown)
        self.assertIn("ok start checks: ", shown)
        self.assertIn(f"rotated {t.SHARED}: -1 +1 readers", shown)
        self.assertIn("2 of 2 rotated files opened with the new key alone, 2 identical", shown)
        for file in (t.OWN, t.STORED):
            self.assertEqual((t.root / file).read_bytes(), first[file], file)
        new1, new2 = t.half(), t.half("m2")
        self.assertEqual(sorted(t.readers(t.SHARED)), sorted([new1, new2, k["root"], k["recovery"]]))
        self.assertEqual(t.halves(t.installed2.read_bytes()), [new2, k["m2"]])
        for name, stored in (("m1new", t.STORED), ("m2new", t.STORED2)):
            held = t.decrypt(stored, "recovery").stdout.decode()
            (t.dir / f"{name}.txt").write_text(re.findall(r"AGE-SECRET-KEY-PQ-1[0-9A-Z]+", held)[0] + "\n")
            self.assertEqual(t.decrypt(t.SHARED, name).stdout, t.plain[t.SHARED], name)
        self.assertEqual(t.decrypt(t.OTHER, "m2new").stdout, t.plain[t.OTHER])
        for old in ("m1", "m2"):
            self.assertNotEqual(t.decrypt(t.SHARED, old).returncode, 0, old)


class Unset(unittest.TestCase):
    FILES = ("secrets/a.yaml", "secrets/b.yaml", "secrets/c.yaml")

    def setUp(self):
        s = self.s = Scratch(post_quantum=("p1",), classical=("c1", "c2"))
        self.addCleanup(s.close)
        self.with_leaf = YAML + "old-leaf: a clan value\n"

    def unset(self, *identities, stub=None):
        result = subprocess.run(
            [sys.executable, str(HERE / "unset_leaf.py"), "old-leaf", *self.FILES],
            env=self.s.env(*identities, path=stub),
            cwd=self.s.root,
            capture_output=True,
            text=True,
        )
        for private in PRIVATE:
            self.assertNotIn(private, result.stdout + result.stderr)
        return result

    def values(self, file):
        document = yaml.safe_load((self.s.root / file).read_text())
        return {key: value for key, value in document.items() if key != "sops"}

    def test_the_leaf_leaves_each_file_and_nothing_else_changes(self):
        s = self.s
        s.encrypt_yaml(self.FILES[0], ["c1", "p1"], text=self.with_leaf)
        s.encrypt_yaml(self.FILES[1], ["c1"], text=self.with_leaf)
        s.encrypt_yaml(self.FILES[2], ["c1"])
        before = {f: self.values(f) for f in self.FILES}
        plain = {f: s.decrypt(f, "c1").stdout.decode() for f in self.FILES}
        readers = {f: s.readers(f) for f in self.FILES}
        untouched = (s.root / self.FILES[2]).read_bytes()
        result = self.unset("c1")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"{self.FILES[0]}: removed old-leaf", result.stdout)
        self.assertIn(f"{self.FILES[2]}: already without old-leaf", result.stdout)
        self.assertEqual(result.stdout.splitlines()[-3:], [f"{f}: false" for f in self.FILES])
        for f in self.FILES[:2]:
            self.assertEqual(self.values(f), {k: v for k, v in before[f].items() if k != "old-leaf"}, f)
            self.assertEqual(s.readers(f), readers[f])
            self.assertEqual(s.decrypt(f, "c1").stdout.decode(), plain[f].replace("old-leaf: a clan value\n", ""))
            self.assertEqual(plain[f].count("old-leaf: a clan value\n"), 1)
        self.assertEqual((s.root / self.FILES[2]).read_bytes(), untouched)
        self.assertEqual(list((s.root / "secrets").glob(".*")), [])

        done = {f: (s.root / f).read_bytes() for f in self.FILES}
        again = self.unset("c1")
        self.assertEqual(again.returncode, 0, again.stderr)
        self.assertEqual(again.stdout.count("already without old-leaf"), 3)
        self.assertEqual({f: (s.root / f).read_bytes() for f in self.FILES}, done)

    def test_the_run_stops_at_the_first_file_it_cannot_change(self):
        s = self.s
        s.encrypt_yaml(self.FILES[0], ["c1"], text=self.with_leaf)
        s.encrypt_yaml(self.FILES[1], ["c2"], text=self.with_leaf)
        s.encrypt_yaml(self.FILES[2], ["c1"], text=self.with_leaf)
        later = (s.root / self.FILES[2]).read_bytes()
        result = self.unset("c1")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn(f"{self.FILES[1]}: sops unset failed", result.stderr)
        self.assertIn("stopped at file 2 of 3", result.stderr)
        self.assertEqual(result.stdout.splitlines()[-3:], [f"{self.FILES[0]}: false", f"{self.FILES[1]}: true", f"{self.FILES[2]}: true"])
        self.assertEqual((s.root / self.FILES[2]).read_bytes(), later)

        resumed = self.unset("c1", "c2")
        self.assertEqual(resumed.returncode, 0, resumed.stderr)
        self.assertIn(f"{self.FILES[0]}: already without old-leaf", resumed.stdout)
        self.assertEqual(resumed.stdout.splitlines()[-3:], [f"{f}: false" for f in self.FILES])

    def test_a_change_to_another_value_is_refused(self):
        s = self.s
        for f in self.FILES:
            s.encrypt_yaml(f, ["c1"], text=self.with_leaf)
        before = {f: (s.root / f).read_bytes() for f in self.FILES}
        result = self.unset("c1", stub=s.stub_sops(UNSET_CHANGES_A_VALUE))
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("another value's ciphertext differs", result.stderr)
        self.assertEqual({f: (s.root / f).read_bytes() for f in self.FILES}, before)
        self.assertEqual(list((s.root / "secrets").glob(".*")), [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
