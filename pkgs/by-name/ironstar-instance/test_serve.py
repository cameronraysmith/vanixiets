"""`serve` with a stand-in for ironstar, in the orders of events in which a wrong one loses data or stays down.

Run as `python3 test_serve.py <ironstar_instance.py> <stand_in.py>`. The stand-in has a form number as ironstar has. A
release is a build and a system; a server that restarts is a killed process and the start-up system.
"""

import contextlib
import json
import os
import pathlib
import shutil
import signal
import socket
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request

PROGRAM = sys.argv.pop(1)

STAND_IN = pathlib.Path(sys.argv.pop(1)).resolve()


def free_port():
    with contextlib.closing(socket.socket()) as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


class Host:
    """A server with one ironstar."""

    def __init__(self, root):
        self.root = pathlib.Path(root)
        self.state = self.root / "state"
        (self.state / "tables").mkdir(parents=True)
        self.start_up = self.root / "start-up"
        self.running = self.root / "current-system"
        self.port = free_port()
        self.process = None
        self.starts = 0

    def build(self, name, form, starts=True):
        path = self.root / name
        starts = "yes" if starts else "no"
        path.write_text(f'#!/bin/sh\nIRONSTAR_FORM={form} IRONSTAR_STARTS={starts} exec {sys.executable} {STAND_IN} "$@"\n')
        path.chmod(0o755)
        unit = self.root / f"system-{name}" / "etc/systemd/system/ironstar-test.service"
        unit.parent.mkdir(parents=True)
        unit.write_text(f"ExecStart=serve {self.root / name}.json {self.root / name}\n")
        return name

    def switch(self, name, program=PROGRAM):
        """As a release does: the new system runs, and a restart still brings the one before."""
        self.stop()
        self.running.unlink(missing_ok=True)
        self.running.symlink_to(self.root / f"system-{name}")
        self.start(name, program)

    def accept(self):
        self.start_up.write_text(f"{os.path.realpath(self.running)}\n")

    def release(self, name):
        self.switch(name)
        assert self.settles() in ("runs", "waits")
        self.accept()

    def restart(self):
        """A power cut."""
        self.stop(signal.SIGKILL)
        self.switch(pathlib.Path(self.start_up.read_text().strip()).name.removeprefix("system-"))

    def start(self, name, helper):
        self.starts += 1
        self.invocation = f"start-{self.starts}"
        program = str(self.root / name)
        self.description = self.root / f"{name}.json"
        description = {
            "unit": "ironstar-test",
            "program": program,
            "stateDirectory": str(self.state),
            "backupDirectory": str(self.state / "backups"),
            "health": f"http://127.0.0.1:{self.port}/health",
            "startUpSystem": str(self.start_up),
        }
        self.description.write_text(json.dumps(description))
        self.log = (self.root / f"log-{self.starts}").open("w+")
        self.process = subprocess.Popen(
            [sys.executable, helper, "serve", str(self.description), program],
            env={
                **os.environ,
                "INVOCATION_ID": self.invocation,
                "OTEL_SERVICE_NAME": "ironstar",
                "IRONSTAR_PORT": str(self.port),
                "IRONSTAR_DATABASE": str(self.state / "ironstar.db"),
                "IRONSTAR_DATA_DIR": str(self.state / "tables"),
            },
            stdout=self.log,
            stderr=self.log,
            start_new_session=True,
        )

    def stop(self, how=signal.SIGTERM):
        if self.process:
            with contextlib.suppress(ProcessLookupError):
                os.killpg(self.process.pid, how)
            self.process.wait()
            self.log.close()
            self.process = None

    def started(self):
        """What the unit's ExecStartPost says."""
        return subprocess.run(
            [sys.executable, PROGRAM, "started", str(self.description)],
            env={**os.environ, "INVOCATION_ID": self.invocation, "MAINPID": str(self.process.pid)},
            capture_output=True,
        ).returncode

    def settles(self, seconds=20):
        waiting = self.state / "versions" / "waiting"
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if self.process.poll() is not None:
                return "ended"
            if waiting.exists() and waiting.read_text() == self.invocation:
                return "waits"
            with contextlib.suppress(OSError):
                urllib.request.urlopen(f"http://127.0.0.1:{self.port}/", timeout=1)
                return "runs"
            time.sleep(0.05)
        raise AssertionError(f"nothing in {seconds} s: {self.said()}")

    def until_runs(self, seconds=20):
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            if self.settles() == "runs":
                return
            time.sleep(0.05)
        raise AssertionError(self.said())

    def said(self):
        return (self.root / f"log-{self.starts}").read_text()

    def enter(self, what):
        urllib.request.urlopen(f"http://127.0.0.1:{self.port}/{what}", data=b"", timeout=5)

    def data(self, folder=None):
        folder = folder or self.state
        with contextlib.closing(sqlite3.connect(folder / "ironstar.db")) as base:
            return (
                base.execute("PRAGMA user_version").fetchone()[0],
                [what for (what,) in base.execute("SELECT what FROM events")],
            )

    def put_back(self, form):
        """`restore`, without the units and the root that it needs."""
        self.stop()
        kept = self.state / "versions" / "kept" / str(form)
        for name in ("ironstar.db", "ironstar.db-wal"):
            (self.state / name).unlink(missing_ok=True)
        shutil.copy(kept / "ironstar.db", self.state / "ironstar.db")
        shutil.rmtree(self.state / "tables")
        shutil.copytree(kept / "tables", self.state / "tables")
        (self.state / "versions" / "build").unlink()


class Serve(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.host = Host(folder.name)
        self.addCleanup(self.host.stop)
        self.old = self.host.build("old", form=1)
        self.new = self.host.build("new", form=2)
        self.same = self.host.build("same", form=1)
        self.broken = self.host.build("broken", form=2, starts=False)
        self.host.release(self.old)
        self.host.enter("a")
        self.kept = self.host.state / "versions" / "kept"

    def test_rejected_while_it_waits(self):
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        self.assertEqual(self.host.started(), 0)
        time.sleep(1)
        self.assertEqual(self.host.settles(), "waits")
        self.host.switch(self.old)
        self.assertEqual(self.host.settles(), "runs")
        self.assertEqual(self.host.data(), (1, ["a"]))
        self.assertNotIn("2", (self.host.state / "tables" / "table").read_text())

    def test_power_cut_before_the_host_starts_from_it(self):
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        self.host.restart()
        self.assertEqual(self.host.settles(), "runs")
        self.assertEqual(self.host.data(), (1, ["a"]))

    def test_accepted(self):
        self.host.release(self.new)
        self.host.until_runs()
        self.host.enter("b")
        self.assertEqual(self.host.data(), (2, ["a", "b"]))
        self.assertEqual(self.host.data(self.kept / "1"), (1, ["a"]))
        self.assertNotIn("2", (self.kept / "1" / "tables" / "table").read_text())
        self.assertFalse((self.host.state / "versions" / "trial").exists())
        self.host.restart()
        self.assertEqual(self.host.settles(), "runs")
        self.assertEqual(self.host.data(), (2, ["a", "b"]))

    def test_going_back_needs_a_person(self):
        self.host.release(self.new)
        self.host.until_runs()
        self.host.enter("b")
        self.host.switch(self.old)
        self.assertEqual(self.host.settles(), "waits")
        self.assertEqual(self.host.started(), 0)
        self.assertIn(f"ironstar-test restore {self.kept / '1' / 'ironstar.db'}", self.host.said())
        self.host.accept()
        time.sleep(1)
        self.assertEqual(self.host.settles(), "waits")
        self.assertEqual(self.host.data(), (2, ["a", "b"]))
        self.assertEqual(self.host.data(self.kept / "1"), (1, ["a"]))
        self.host.put_back(1)
        self.host.switch(self.old)
        self.assertEqual(self.host.settles(), "runs")
        self.assertEqual(self.host.data(), (1, ["a"]))

    def test_a_second_release_copies_anew(self):
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        self.host.switch(self.old)
        self.assertEqual(self.host.settles(), "runs")
        self.host.enter("c")
        self.host.release(self.new)
        self.host.until_runs()
        self.assertEqual(self.host.data(self.kept / "1"), (1, ["a", "c"]))
        self.assertEqual(self.host.data(), (2, ["a", "c"]))

    def test_half_a_copy_does_not_count(self):
        half = self.host.state / "versions" / "kept.unfinished"
        half.mkdir()
        (half / "ironstar.db").write_text("half")
        self.host.release(self.new)
        self.host.until_runs()
        self.assertEqual(self.host.data(self.kept / "1"), (1, ["a"]))

    def test_killed_while_it_waits_and_after_the_mark(self):
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        self.host.stop(signal.SIGKILL)
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        self.host.stop(signal.SIGKILL)
        self.host.accept()
        (self.host.state / "versions" / "build").write_text(str(self.host.root / self.new))
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "runs")
        self.assertEqual(self.host.data(), (2, ["a"]))

    def test_does_not_start(self):
        self.host.switch(self.broken)
        self.assertEqual(self.host.settles(), "ended")
        self.assertNotEqual(self.host.process.returncode, 0)
        self.assertNotEqual(self.host.started(), 0)
        self.host.switch(self.old)
        self.assertEqual(self.host.settles(), "runs")
        self.assertEqual(self.host.data(), (1, ["a"]))

    def test_same_form_does_not_wait(self):
        self.host.switch(self.same)
        self.assertEqual(self.host.settles(), "runs")
        self.host.enter("d")
        self.host.switch(self.old)
        self.assertEqual(self.host.settles(), "runs")
        self.assertEqual(self.host.data(), (1, ["a", "d"]))

    def test_a_word_of_an_earlier_start_does_not_count(self):
        self.host.switch(self.broken)
        self.assertEqual(self.host.settles(), "ended")
        (self.host.state / "versions" / "waiting").write_text("start-0")
        self.assertNotEqual(self.host.started(), 0)

    def test_no_copy_while_it_waits(self):
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        copy = [sys.executable, PROGRAM, "copy", str(self.host.description)]
        self.assertEqual(subprocess.run(copy, capture_output=True).returncode, 0)
        self.assertFalse((self.host.state / "backups").exists())
        self.assertEqual(self.host.data(), (1, ["a"]))

    def new_was_stopped_before_it_opened_the_data(self):
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        self.host.stop(signal.SIGKILL)
        self.host.accept()
        versions = self.host.state / "versions"
        (versions / "build").write_text(str(self.host.root / self.new))
        (versions / "forms").write_text(json.dumps({str(self.host.root / self.old): 1, str(self.host.root / self.new): 2}))

    def test_return_cut_off_before_the_copy_is_whole(self):
        self.new_was_stopped_before_it_opened_the_data()
        line = "    new.rename(kept / str(form))"
        text = pathlib.Path(PROGRAM).read_text()
        self.assertEqual(text.count(line), 1)
        cut = self.host.root / "cut.py"
        cut.write_text(text.replace(line, f"    os._exit(9)\n{line}"))
        self.host.switch(self.old, program=str(cut))
        self.assertEqual(self.host.settles(), "ended")
        self.host.switch(self.new)
        self.host.until_runs()
        self.assertEqual(self.host.data(self.kept / "1"), (1, ["a"]))

    def test_return_cut_off_after_the_copy(self):
        self.new_was_stopped_before_it_opened_the_data()
        line = "    after = try_build("
        text = pathlib.Path(PROGRAM).read_text()
        self.assertEqual(text.count(line), 1)
        cut = self.host.root / "cut.py"
        cut.write_text(text.replace(line, f"    os._exit(9)\n{line}"))
        self.host.switch(self.old, program=str(cut))
        self.assertEqual(self.host.settles(), "ended")
        self.host.switch(self.new)
        self.host.until_runs()
        self.host.switch(self.old)
        self.assertEqual(self.host.settles(), "waits")

    def test_a_later_system_with_the_same_service_counts(self):
        self.host.switch(self.new)
        self.assertEqual(self.host.settles(), "waits")
        later = self.host.root / "system-later"
        shutil.copytree(self.host.root / f"system-{self.new}", later)
        self.host.start_up.write_text(f"{later}\n")
        self.host.until_runs()


if __name__ == "__main__":
    unittest.main(verbosity=2)
