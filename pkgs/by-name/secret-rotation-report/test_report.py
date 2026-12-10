"""Tests of secret-rotation-report on scratch repositories made here.

Every age key is generated inside the test and every encrypted file is
encrypted here; nothing committed is ciphertext or a real key.
"""

import datetime
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import report  # noqa: E402

DAY = datetime.date(2026, 1, 1)


def run(*args, cwd, env=None):
    result = subprocess.run(args, cwd=cwd, env=env, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(f"{' '.join(args)}: {result.stderr}")
    return result.stdout.strip()


class Scratch:
    """A git repository with two throwaway age keys and one sops file."""

    def __init__(self):
        self.dir = Path(tempfile.mkdtemp())
        self.root = self.dir / "repo"
        self.root.mkdir()
        self.keys = {}
        for name in ("alpha", "beta"):
            key = self.dir / f"{name}.txt"
            run("age-keygen", "-o", str(key), cwd=self.dir)
            self.keys[name] = run("age-keygen", "-y", str(key), cwd=self.dir)
        identities = self.dir / "identities.txt"
        identities.write_text("".join((self.dir / f"{n}.txt").read_text() for n in self.keys))
        self.env = {
            **os.environ,
            "HOME": str(self.dir),
            "SOPS_AGE_KEY_FILE": str(identities),
            "GIT_AUTHOR_NAME": "test",
            "GIT_AUTHOR_EMAIL": "test@example.invalid",
            "GIT_COMMITTER_NAME": "test",
            "GIT_COMMITTER_EMAIL": "test@example.invalid",
        }
        self.git("init", "-q")
        self.commits = 0

    def git(self, *args):
        return run("git", *args, cwd=self.root, env=self.env)

    def sops(self, *args):
        return run("sops", "--config", ".sops.yaml", *args, cwd=self.root, env=self.env)

    def readers(self, *names):
        recipients = ",".join(self.keys[n] for n in names)
        (self.root / ".sops.yaml").write_text(
            f"creation_rules:\n  - path_regex: secrets/.*\n    age: {recipients}\n"
        )

    def create(self, path, values, *names):
        self.readers(*names)
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text("".join(f"{k}: {v}\n" for k, v in values.items()))
        self.sops("-e", "-i", path)

    def commit(self, message):
        self.commits += 1
        stamp = f"2025-01-{self.commits:02d}T12:00:00+00:00"
        self.git("add", "-A")
        env = {**self.env, "GIT_AUTHOR_DATE": stamp, "GIT_COMMITTER_DATE": stamp}
        run("git", "commit", "-q", "-m", message, cwd=self.root, env=env)
        return self.git("rev-parse", "HEAD")

    def close(self):
        shutil.rmtree(self.dir)


def registry(secrets, keys=None, destroyed=()):
    return {
        "places": {"console": {"description": "a console"}},
        "classes": {
            "token": {
                "intervalDays": 90,
                "expiryLeadDays": None,
                "triggers": ["exposure", "reader-removed"],
                "neverReplaced": False,
            },
            "certificate": {
                "intervalDays": None,
                "expiryLeadDays": 30,
                "triggers": ["exposure", "reader-removed"],
                "neverReplaced": False,
            },
            "fixture": {"intervalDays": None, "triggers": [], "neverReplaced": True},
        },
        "readerKeys": {
            name: {"recipient": recipient, "type": "x25519", "custody": ["file"], "holder": "test"}
            for name, recipient in (keys or {}).items()
        },
        "destroyedReaders": list(destroyed),
        "datedBatches": {},
        "secrets": secrets,
        "resolved": {},
    }


def legacy(path, key, **fields):
    return {
        f"legacy:{path}#{key}": {
            "store": "legacy",
            "select": f"{path}#{key}",
            "class": "token",
            "place": "console",
            "procedure": "reissue-legacy",
            "mirrors": [],
            "unlocks": [],
            **fields,
        }
    }


def commit_of(scratch, path, key, secrets=None):
    entry_id = f"legacy:{path}#{key}"
    secrets = secrets or legacy(path, key)
    tree = report.Tree(scratch.root)
    [value] = report.values_of(tree, registry(secrets), entry_id, secrets[entry_id], None)
    return value["commit"]


class Dates(unittest.TestCase):
    def setUp(self):
        self.s = Scratch()

    def tearDown(self):
        self.s.close()

    def multi(self, *names):
        self.s.create("secrets/multi.yaml", {"one": "1", "two": "2", "three": "3"}, *names)
        return self.s.commit("create")

    def test_updatekeys_keeps_the_date(self):
        created = self.multi("alpha")
        self.s.readers("alpha", "beta")
        self.s.sops("updatekeys", "-y", "secrets/multi.yaml")
        self.s.commit("updatekeys")
        self.assertEqual(commit_of(self.s, "secrets/multi.yaml", "one"), created)

    def test_a_data_key_renewal_with_new_readers_keeps_the_date(self):
        created = self.multi("alpha", "beta")
        self.s.readers("alpha")
        self.s.sops("updatekeys", "-y", "secrets/multi.yaml")
        self.s.sops("-r", "-i", "secrets/multi.yaml")
        self.s.commit("updatekeys and rotate")
        self.assertEqual(commit_of(self.s, "secrets/multi.yaml", "one"), created)

    def test_a_bare_rotate_across_a_multi_value_file_keeps_the_date(self):
        created = self.multi("alpha")
        self.s.sops("-r", "-i", "secrets/multi.yaml")
        self.s.commit("rotate")
        self.assertEqual(commit_of(self.s, "secrets/multi.yaml", "one"), created)

    def test_a_changed_single_value_is_marked_as_not_distinguishable(self):
        self.s.create("secrets/single.yaml", {"only": "1"}, "alpha")
        self.s.commit("create")
        entry_id = "legacy:secrets/single.yaml#only"
        secrets = legacy("secrets/single.yaml", "only")
        [first] = report.values_of(report.Tree(self.s.root), registry(secrets), entry_id, secrets[entry_id], None)
        self.assertIsNone(first["uncertain"])
        self.s.sops("-r", "-i", "secrets/single.yaml")
        self.s.commit("rotate or replace")
        [later] = report.values_of(report.Tree(self.s.root), registry(secrets), entry_id, secrets[entry_id], None)
        self.assertEqual(later["uncertain"], report.UNCERTAIN)

    def test_a_new_value_takes_a_new_date(self):
        created = self.multi("alpha")
        self.s.sops("set", "secrets/multi.yaml", '["two"]', '"22"')
        replaced = self.s.commit("set two")
        self.assertEqual(commit_of(self.s, "secrets/multi.yaml", "two"), replaced)
        self.assertEqual(commit_of(self.s, "secrets/multi.yaml", "one"), created)

    def test_deleting_a_key_leaves_the_others(self):
        created = self.multi("alpha")
        self.s.sops("unset", "secrets/multi.yaml", '["three"]')
        self.s.commit("unset three")
        self.assertEqual(commit_of(self.s, "secrets/multi.yaml", "one"), created)

    def test_a_rename_keeps_the_date(self):
        created = self.multi("alpha")
        self.s.git("mv", "secrets/multi.yaml", "secrets/renamed.yaml")
        self.s.commit("rename")
        self.assertEqual(commit_of(self.s, "secrets/renamed.yaml", "one"), created)

    def test_a_removed_reader_makes_a_value_due_unless_destroyed(self):
        self.multi("alpha", "beta")
        self.s.readers("alpha")
        self.s.sops("updatekeys", "-y", "secrets/multi.yaml")
        removed = self.s.commit("remove beta")
        secrets = legacy("secrets/multi.yaml", "one")
        keys = {"alpha": self.s.keys["alpha"]}
        due = report.build(registry(secrets, keys), report.Tree(self.s.root), DAY, None, None)["due"]
        self.assertEqual([row["id"] for row in due], ["legacy:secrets/multi.yaml#one"])
        self.assertEqual(due[0]["due"], "now")
        self.assertEqual(due[0]["removedReaders"], [f"{self.s.keys['beta']} [left in {removed[:12]} on 2025-01-02]"])
        destroyed = registry(secrets, keys, destroyed=[self.s.keys["beta"]])
        self.assertEqual(report.build(destroyed, report.Tree(self.s.root), DAY, None, None)["due"], [])

    def test_without_history_dates_are_file_level(self):
        self.multi("alpha")
        copy = self.s.dir / "copy"
        shutil.copytree(self.s.root, copy, ignore=shutil.ignore_patterns(".git"))
        built = report.build(registry(legacy("secrets/multi.yaml", "one")), report.Tree(copy), DAY, None, None)
        self.assertFalse(built["history"])
        self.assertIn("No git history", report.render(built))


class Sections(unittest.TestCase):
    """The rules that decide where a value is listed, on values given as data."""

    token = {"intervalDays": 90, "triggers": ["reader-removed"], "neverReplaced": False}
    certificate = {"intervalDays": None, "expiryLeadDays": 30, "triggers": [], "neverReplaced": False}
    fixture = {"intervalDays": None, "triggers": [], "neverReplaced": True}

    def test_a_value_is_due_on_the_last_day_of_its_interval(self):
        value = {"date": datetime.date(2026, 1, 1), "removed": []}
        self.assertEqual(report.classify(value, {}, self.token, [], datetime.date(2026, 4, 1))[0], "due")
        self.assertEqual(report.classify(value, {}, self.token, [], datetime.date(2026, 3, 31))[0], "later")

    def test_a_certificate_is_due_its_lead_before_it_expires(self):
        value = {"date": datetime.date(2026, 1, 1), "removed": [], "expires": "2026-05-01"}
        self.assertEqual(report.classify(value, {}, self.certificate, [], datetime.date(2026, 4, 1))[0], "due")
        self.assertEqual(report.classify(value, {}, self.certificate, [], datetime.date(2026, 3, 31))[0], "later")

    def test_a_fixture_is_never_due_even_with_a_removed_reader(self):
        value = {"date": datetime.date(2020, 1, 1), "removed": ["age1someone"]}
        self.assertEqual(report.classify(value, {}, self.fixture, [], DAY)[0], "never")

    def test_an_unrecorded_procedure_is_a_question_not_a_step(self):
        s = Scratch()
        try:
            s.create("secrets/multi.yaml", {"one": "1"}, "alpha")
            s.commit("create")
            secrets = legacy("secrets/multi.yaml", "one", procedure="unrecorded", place="unrecorded")
            built = report.build(registry(secrets), report.Tree(s.root), DAY, None, None)
            kinds = sorted(p["kind"] for p in built["problems"])
            self.assertEqual(kinds, ["place", "procedure"])
        finally:
            s.close()

    def test_a_fixture_is_counted_and_never_listed(self):
        s = Scratch()
        try:
            s.create("secrets/test.yaml", {"canary": "x"}, "alpha", "beta")
            s.commit("create")
            s.readers("alpha")
            s.sops("updatekeys", "-y", "secrets/test.yaml")
            s.commit("remove beta")
            secrets = legacy("secrets/test.yaml", "canary", **{"class": "fixture", "procedure": None, "place": None})
            built = report.build(registry(secrets), report.Tree(s.root), DAY, None, None)
            self.assertEqual(built["due"], [])
            self.assertEqual(built["problems"], [])
            self.assertEqual(built["neverDue"], {"fixture": 1})
            self.assertNotIn("canary", report.render(built))
        finally:
            s.close()


def row(value_id, place="clan", procedure="regenerate", overlap=False, mirrors=(), hosts=("magnetite",)):
    entry, _, host = value_id.partition("@")
    store = entry.split(":", 1)[0]
    return {
        "id": value_id,
        "entry": entry,
        "store": {"sops": "clan-secret"}.get(store, store),
        "select": entry.split(":", 1)[1],
        "intervalDays": 365,
        "class": "service-shared",
        "origin": "generated",
        "place": place,
        "procedure": procedure,
        "overlap": overlap,
        "mirrors": list(mirrors),
        "hosts": [host] if host else list(hosts),
        "due": "2026-01-01",
    }


class Batches(unittest.TestCase):
    """Grouping, ordering and steps of the due values, on rows given as data."""

    places = {"places": {"clan": {"description": "clan"}, "cloudflare": {"description": "Cloudflare"}}}

    def plan(self, due, others=()):
        rows = {}
        for r in list(due) + list(others):
            rows.setdefault(r["entry"], []).append(r)
        return report.plan_batches(due, rows, self.places)

    def test_two_generators_on_one_host_share_a_batch_and_one_update(self):
        batches = self.plan([row("vars:greptimedb-users@magnetite"), row("vars:perses-encryption-key@magnetite")])
        self.assertEqual(len(batches), 1)
        [batch] = batches
        self.assertEqual(batch["hosts"], ["magnetite"])
        self.assertEqual(batch["update"], "clan machines update magnetite")
        commands = [s for e in batch["entries"] for s in e["steps"]]
        self.assertIn("$ clan vars generate magnetite --regenerate --generator greptimedb-users", commands)
        self.assertIn("$ clan vars generate magnetite --regenerate --generator perses-encryption-key", commands)

    def test_a_certificate_authority_comes_before_its_certificates(self):
        ca = row("vars:otel-ca", procedure="ca-overlap", hosts=("cinnabar", "magnetite"))
        certs = [row("vars:otel-cert@cinnabar"), row("vars:otel-cert@magnetite")]
        [batch] = self.plan([ca], certs)
        self.assertEqual([e["id"] for e in batch["entries"]], ["vars:otel-ca", "vars:otel-cert@cinnabar", "vars:otel-cert@magnetite"])
        self.assertIn("beside the old one", batch["entries"][0]["steps"][0])

    def test_a_due_certificate_authority_precedes_a_certificate_due_sooner(self):
        ca = row("vars:otel-ca@magnetite", procedure="ca-overlap")
        cert = row("vars:otel-cert@magnetite")
        cert["due"] = "2025-12-01"
        [batch] = self.plan([cert, ca])
        self.assertEqual([e["id"] for e in batch["entries"]], ["vars:otel-ca@magnetite", "vars:otel-cert@magnetite"])

    def test_a_copy_joins_the_batch_of_its_value(self):
        due = row("legacy:secrets/shared.yaml#KEY", place="cloudflare", procedure="reissue-legacy", mirrors=["vars:bundle/key"], hosts=())
        copy = row("vars:bundle/key", place="clan", hosts=("magnetite",))
        [batch] = self.plan([due], [copy])
        self.assertEqual([e["id"] for e in batch["entries"]], ["legacy:secrets/shared.yaml#KEY", "vars:bundle/key"])
        self.assertTrue(batch["entries"][1]["steps"][0].startswith("Put the new value of legacy:secrets/shared.yaml#KEY"))
        self.assertEqual(batch["update"], "clan machines update magnetite")

    def test_overlapping_values_come_first(self):
        late = row("sops:b-token", place="cloudflare", procedure="reissue-clan-secret", hosts=())
        early = row("sops:a-token", place="cloudflare", procedure="reissue-clan-secret", overlap=True, hosts=())
        late["select"], early["select"] = "z-token", "a-token"
        [batch] = self.plan([late, early])
        self.assertEqual(batch["entries"][0]["id"], "sops:a-token")
        late_first = row("sops:a-token", place="cloudflare", procedure="reissue-clan-secret", hosts=())
        overlapping = row("sops:b-token", place="cloudflare", procedure="reissue-clan-secret", overlap=True, hosts=())
        [batch] = self.plan([late_first, overlapping])
        self.assertEqual(batch["entries"][0]["id"], "sops:b-token")


class Steps(unittest.TestCase):
    """The steps a row's procedure gives it, on rows given as data."""

    expiry = "Set its expiry at the issuer to 120 days from issue."

    def issued(self, procedure, place):
        r = row("outside:grant", place=place, procedure=procedure, hosts=())
        r.update({"class": "forge-token", "origin": "issued", "intervalDays": 90})
        return r

    def test_a_relogin_revokes_at_its_place_then_signs_in_again(self):
        steps = report.steps(self.issued("relogin", "google-account"))
        self.assertEqual(
            steps[0],
            "Revoke it at google-account, then sign in again in the application that holds it, which stores the new value.",
        )

    def test_a_device_bound_grant_only_signs_in_again(self):
        r = self.issued("relogin", "google-account")
        r.update({"class": "device-bound-grant", "intervalDays": 7})
        self.assertEqual(
            report.steps(r)[0],
            "Sign in again in the application that holds it, which stores the new value; "
            "the old grant ends by itself, so there is nothing to revoke.",
        )

    def test_a_relogin_forge_token_gets_no_issuer_expiry(self):
        self.assertNotIn(self.expiry, report.steps(self.issued("relogin", "google-account")))

    def test_another_forge_token_gets_the_issuer_expiry(self):
        self.assertIn(self.expiry, report.steps(self.issued("reissue-legacy", "github-cameron")))


class Custody(unittest.TestCase):
    def test_a_stolen_key_opens_what_the_keys_it_unlocks_read(self):
        keys = {"operator": "age1operator", "machine": "age1machine", "offline": "age1offline"}
        registry_ = registry(
            {
                "sops:machine-age.key": {"unlocks": ["machine"]},
                "vars:service-token": {"unlocks": []},
                "vars:backup-key": {"unlocks": []},
            },
            keys,
        )
        registry_["readerKeys"]["offline"]["custody"] = ["offline"]
        rows = {
            "sops:machine-age.key": [{"entry": "sops:machine-age.key", "readers": ["age1operator"]}],
            "vars:service-token": [{"entry": "vars:service-token", "readers": ["age1machine"]}],
            "vars:backup-key": [{"entry": "vars:backup-key", "readers": ["age1offline"]}],
        }
        listed = {k["key"]: k for k in report.custody(registry_, rows)}
        self.assertNotIn("offline", listed)
        self.assertEqual(listed["operator"]["opens"], ["sops:machine-age.key", "vars:service-token"])
        self.assertEqual(listed["operator"]["through"], ["machine"])


def millis(day):
    return int(datetime.datetime(day.year, day.month, day.day, 12, tzinfo=datetime.timezone.utc).timestamp() * 1000)


def grant(signed_in, updated=None, cause=None):
    updated = updated or signed_in
    return {
        "sealed": False,
        "authorizedAt": millis(signed_in),
        "refreshExpires": None,
        "disabledCause": cause,
        "updatedAt": millis(updated) // 1000,
    }


class Grants(unittest.TestCase):
    """Dating a device-bound grant from its sign-in time, with the reader injected."""

    entry_id = "outside:omp-grant"
    probe = {"host": "elsewhere", "database": "/home/worker/.omp/agent/agent.db", "python": "/bin/python3"}

    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)

    def built(self, grants, **fields):
        reg = registry({})
        reg["classes"]["device-bound-grant"] = {
            "intervalDays": 7,
            "expiryLeadDays": 1,
            "triggers": ["exposure", "issuer-expiry"],
            "neverReplaced": False,
        }
        reg["secrets"] = {
            self.entry_id: {
                "store": "outside",
                "select": "a grant",
                "class": "device-bound-grant",
                "place": "console",
                "procedure": "relogin",
                "mirrors": [],
                "unlocks": [],
                "probe": self.probe,
                **fields,
            }
        }
        return report.build(reg, report.Tree(self.dir), DAY, None, None, grants=grants)

    def unknown(self, built):
        self.assertEqual(built["due"], [])
        [problem] = [p for p in built["problems"] if p["subject"] == self.entry_id]
        return problem["question"]

    def test_a_grant_signed_in_within_its_week_is_not_due(self):
        signed_in = DAY - datetime.timedelta(days=2)
        built = self.built(lambda probe: [{"sealed": False, "authorizedAt": millis(signed_in), "refreshExpires": None}])
        self.assertEqual(built["due"], [])
        self.assertEqual(built["problems"], [])
        self.assertEqual(built["notYetDue"], 1)

    def test_a_grant_past_its_expiry_is_due(self):
        signed_in = datetime.date(2025, 12, 20)
        rows = [
            {"sealed": False, "authorizedAt": millis(signed_in - datetime.timedelta(days=30)), "refreshExpires": None},
            {"sealed": False, "authorizedAt": millis(signed_in), "refreshExpires": None},
        ]
        [row] = self.built(lambda probe: rows)["due"]
        self.assertEqual(row["last"], "2025-12-20")
        self.assertEqual(row["due"], "2025-12-26")
        self.assertIn("expires 2025-12-27, 1 d lead", row["reasons"])

    def test_refresh_expires_sets_the_expiry_when_present(self):
        signed_in = DAY - datetime.timedelta(days=2)
        rows = [{"sealed": False, "authorizedAt": millis(signed_in), "refreshExpires": millis(DAY)}]
        [row] = self.built(lambda probe: rows)["due"]
        self.assertEqual(row["due"], "2025-12-31")

    def test_a_sealed_row_stays_unknown_with_its_reason(self):
        question = self.unknown(self.built(lambda probe: [{"sealed": True}]))
        self.assertIn("is sealed", question)

    def test_an_unreachable_host_stays_unknown_with_its_reason(self):
        def unreachable(probe):
            raise report.GrantUnreadable(f"ssh to {probe['host']}: Connection refused")

        question = self.unknown(self.built(unreachable))
        self.assertIn("ssh to elsewhere: Connection refused", question)

    def test_without_the_flag_the_grant_stays_unknown(self):
        question = self.unknown(self.built(None))
        self.assertIn("not known without --omp-grants", question)

    def test_a_grant_omp_disabled_last_is_due_with_its_cause(self):
        rows = [grant(datetime.date(2025, 12, 28), datetime.date(2025, 12, 30), "invalid_grant")]
        due = self.built(lambda probe: rows)["due"]
        self.assertEqual([r["id"] for r in due], [self.entry_id])
        self.assertEqual(due[0]["due"], "2025-12-29")
        self.assertIn("omp disabled the grant on 2025-12-30: invalid_grant", due[0]["reasons"])

    def test_an_older_disabled_row_leaves_the_newer_live_grant_dated(self):
        rows = [
            grant(datetime.date(2025, 12, 10), datetime.date(2025, 12, 17), "invalid_grant"),
            grant(datetime.date(2025, 12, 30), datetime.date(2025, 12, 31)),
        ]
        built = self.built(lambda probe: rows)
        self.assertEqual(built["due"], [])
        self.assertEqual(built["problems"], [])
        self.assertEqual(built["notYetDue"], 1)

    def test_another_host_is_not_read_without_a_user(self):
        with self.assertRaisesRegex(report.GrantUnreadable, "no user"):
            report.read_grants(self.probe)

    def test_the_host_script_prints_only_sign_in_and_disable_fields(self):
        database = Path(self.dir) / "agent.db"
        db = sqlite3.connect(database)
        db.execute("PRAGMA journal_mode=WAL")
        db.execute(
            "CREATE TABLE auth_credentials (provider TEXT, credential_type TEXT, data TEXT,"
            " salt TEXT, disabled_cause TEXT, identity_key TEXT, created_at INTEGER, updated_at INTEGER)"
        )
        secret = {"refresh": "SECRET-TOKEN", "authorizedAt": 1000, "refreshExpires": 2000}
        db.executemany(
            "INSERT INTO auth_credentials (provider, credential_type, data, salt, disabled_cause, updated_at)"
            " VALUES (?, ?, ?, ?, ?, ?)",
            [
                ("google-ai-ultra", "oauth", json.dumps(secret), None, None, 10),
                ("google-ai-ultra", "oauth", "c2VhbGVk", "salt", None, 20),
                ("google-ai-ultra", "oauth", json.dumps({**secret, "authorizedAt": 3000}), None, "invalid_grant", 30),
                ("openrouter", "api_key", json.dumps({**secret, "authorizedAt": 4000}), None, None, 40),
            ],
        )
        db.commit()
        result = subprocess.run(
            [sys.executable, "-", str(database), report.GRANT_PROVIDER],
            input=report.grant_script(),
            capture_output=True,
            text=True,
            check=True,
        )
        db.close()
        self.assertNotIn("SECRET", result.stdout)
        self.assertEqual(
            json.loads(result.stdout),
            [
                {"sealed": False, "disabledCause": None, "updatedAt": 10, "authorizedAt": 1000, "refreshExpires": 2000},
                {"sealed": True, "disabledCause": None, "updatedAt": 20},
                {
                    "sealed": False,
                    "disabledCause": "invalid_grant",
                    "updatedAt": 30,
                    "authorizedAt": 3000,
                    "refreshExpires": 2000,
                },
            ],
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)
