import json
import os
import sys
import tempfile
import unittest
from unittest import mock

import deploy_request_record as D

CLOSURE = "/nix/store/" + "0" * 32 + "-nixos-system-a-26.11"
# Fields that must stay on the deployer's host, each with a text of its own.
KEPT = {"reason": "SECRET-reason", "command": "SECRET-command", "requester": "SECRET-requester",
        "session": "SECRET-session", "target": "SECRET-target"}


def request(number, **fields):
    return KEPT | {
        "id": f"{number:012x}", "verb": "deploy", "machine": "alpha", "commit": "a" * 40, "closure": CLOSURE,
        "previous": None, "hold": None, "hours": 24, "steering": False, "outcome": "deployed",
        "ts": "2026-01-01T00:00:00Z", "finished": "2026-01-01T00:05:00Z",
    } | fields


class Record(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.requests, self.out, self.state = (os.path.join(folder.name, n) for n in ("requests", "out", "state"))

    def write(self, *requests):
        with open(self.requests, "a") as f:
            f.writelines((r if isinstance(r, str) else json.dumps(r)) + "\n" for r in requests)

    def run_once(self):
        argv = ["x", "--requests", self.requests, "--out", self.out, "--state", self.state]
        with mock.patch.object(sys, "argv", argv), open(os.devnull, "w") as null, \
                mock.patch.object(sys, "stdout", null), mock.patch.object(sys, "stderr", null):
            return D.main()

    def lines(self):
        if not os.path.exists(self.out):
            return []
        with open(self.out) as f:
            return [json.loads(line) for line in f if line.strip()]

    def ids(self):
        return [int(line["id"], 16) for line in self.lines()]

    def test_only_the_columns_leave(self):
        self.write(request(1))
        self.assertEqual(self.run_once(), 0)
        self.assertEqual(self.lines(), [{
            "id": "000000000001", "host": "alpha", "commit": "a" * 40, "closure": CLOSURE, "outcome": "deployed",
            "finished_at": "2026-01-01T00:05:00Z", "ts": "2026-01-01T00:00:00Z"}])
        with open(self.out) as f:
            self.assertNotIn("SECRET", f.read())

    def test_a_line_is_written_once(self):
        self.write(request(1))
        self.run_once()
        self.write(request(2))
        self.run_once()
        self.assertEqual(self.ids(), [1, 2])

    def test_only_deploys_of_a_machine(self):
        self.write(request(1, verb="release", outcome="released"), request(2, machine=None, outcome="refused"), request(3, verb=None))
        self.assertEqual(self.run_once(), 0)
        self.assertEqual(self.ids(), [3])

    def test_what_was_not_reached_is_absent(self):
        self.write(request(1, outcome="refused", commit=None, closure=None))
        self.run_once()
        self.assertEqual([sorted(line) for line in self.lines()], [["finished_at", "host", "id", "outcome", "ts"]])

    def test_a_line_without_the_form_is_counted_and_fails_one_run(self):
        self.write(request(1), "no json", "[]", request(2, id="SECRET"), request(3, outcome="SECRET text"), request(4, finished=None),
                   request(5, ts="yesterday"), request(6, commit="SECRET"), request(7, closure="SECRET"), request(8, machine="Not A Host"),
                   request(9, verb="SECRET"), request(10))
        self.assertEqual(self.run_once(), 1)
        self.assertEqual(self.ids(), [1, 10])
        with open(self.state) as f:
            self.assertEqual(json.load(f)["malformed"], 10)
        self.assertEqual(self.run_once(), 0)

    def test_a_line_that_is_still_being_written_waits(self):
        whole = json.dumps(request(1)) + "\n"
        with open(self.requests, "w") as f:
            f.write(whole[:40])
        self.assertEqual(self.run_once(), 0)
        with open(self.requests, "a") as f:
            f.write(whole[40:])
        self.assertEqual(self.run_once(), 0)
        self.assertEqual(self.ids(), [1])

    def test_a_file_that_began_anew_is_read_from_its_start(self):
        self.write(request(1), request(2))
        self.run_once()
        os.remove(self.requests)
        self.write(request(3))
        self.run_once()
        self.assertEqual(self.ids(), [1, 2, 3])

    def test_a_cut_line_spoils_no_other(self):
        with open(self.out, "w") as f:
            f.write('{"id": "cut')
        self.write(request(1))
        self.run_once()
        with open(self.out) as f:
            self.assertEqual([line[:6] for line in f.read().splitlines()], ['{"id":', '{"id":'])

    def test_no_requests_yet(self):
        self.assertEqual(self.run_once(), 0)
        self.assertEqual(self.lines(), [])


if __name__ == "__main__":
    unittest.main()
