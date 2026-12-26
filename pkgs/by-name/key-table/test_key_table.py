"""Tests of the rows that the program at $KEY_TABLE makes of a small tree."""

import base64
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path

from reader_keys import header
from recipients import plant

SPEC = importlib.util.spec_from_file_location("key_table", os.environ["KEY_TABLE"])
key_table = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(key_table)

ROOT = "age1tagpq1root"
ALPHA = "age1pq1alpha"
HOME = "age1pq1home"
LOGIN = "ssh-ed25519 " + base64.b64encode(b"login").decode()
BRIDGE = "secrets/bridge/home.enc"

FILES = {
    ".sops.yaml": "creation_rules:\n"
    f"  - path_regex: secrets/bridge/.*\n    key_groups: [{{age: [{ROOT}, {ALPHA}]}}]\n"
    f"  - path_regex: secrets/home/.*\n    key_groups: [{{age: [{ROOT}, {HOME}]}}]\n",
    "modules/home/security/root-key/41.txt": f"# Serial: 41, Slot: 1\n# Recipient: {ROOT}\n",
    "sops/users/root/key.json": [{"publickey": ROOT, "type": "age"}],
    "sops/groups/keepers/users/root": None,
    "vars/per-machine/alpha/service/token/secret": header(ROOT, ALPHA),
    "vars/per-machine/alpha/service/token/groups/keepers": None,
    BRIDGE: header(ROOT, ALPHA),
    "secrets/home/one.yaml": header(ROOT, HOME),
}


def reader(recipient, custody, holder, role):
    return {"recipient": recipient, "custody": [custody], "holder": holder, "roles": [role], "places": []}


FACTS = {
    "readerKeys": {
        "ada-home": reader(HOME, "file", "ada", "home"),
        "alpha": reader(ALPHA, "file", "alpha", "machine"),
        "root-1": reader(ROOT, "hardware", "ada", "root"),
    },
    "unlocks": {f"legacy:{BRIDGE}#data": ["ada-home"]},
    "backupRecipients": [ROOT],
    "releaseSigners": [],
    "logins": [
        {"host": "alpha", "account": "root", "line": f'from="::1",restrict {LOGIN}'},
        {"host": "beta", "account": "ada", "line": LOGIN},
    ],
    "terminals": [],
}


class Rows(unittest.TestCase):
    def tree(self, **changes):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        plant(Path(scratch.name), {**FILES, **changes})
        return key_table.Tree(Path(scratch.name), FACTS)

    def test_what_each_key_opens(self):
        self.assertEqual(
            key_table.opening_rows(self.tree()),
            [
                [
                    "`root-1`", "ada", "hardware key, number 41",
                    "**everything**, through the group `keepers` (1 file) and the rules of `.sops.yaml` (2 files); "
                    "and the nightly off-host copies of Kanidm and Rauthy",
                    "3",
                ],
                [
                    "`alpha`", "alpha", "file on a machine",
                    "files under the rule `secrets/bridge/*` (1); the secrets of alpha (1); "
                    f"and through `{BRIDGE}`, which holds that key, all that `ada-home` opens",
                    "2",
                ],
                ["`ada-home`", "ada", "file on a machine", "files under the rule `secrets/home/*` (1)", "1"],
            ],
        )

    def test_where_a_login_key_is_admitted(self):
        key = {"key": LOGIN, "use": "login", "holder": "ada"}
        self.assertEqual(key_table.does_text(self.tree(), key), "logs in as ada on beta and as root on alpha")

    def test_a_key_without_a_name_is_refused(self):
        with self.assertRaisesRegex(SystemExit, "can open secrets/home/one.yaml"):
            self.tree(**{"secrets/home/one.yaml": header(ROOT, "age1stranger")})


if __name__ == "__main__":
    unittest.main()
