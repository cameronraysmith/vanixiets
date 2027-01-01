"""export-record against a PostgreSQL with nixbot's schema, a clone and logs.

PROGRAM is the command of the program under test, and psql reaches the database through its
environment.
"""

import json
import os
import pathlib
import subprocess
import tempfile
import unittest

import zstandard

RESET = """
TRUNCATE projects, work_queue RESTART IDENTITY CASCADE;
INSERT INTO projects (forge, forge_repo_id, owner, name, default_branch, url) VALUES
  ('github', '1', 'acme', 'mono', 'main', 'x'), ('github', '2', 'acme', 'other', 'main', 'x');
"""


def run(*command, **options):
    return subprocess.run(command, check=True, text=True, stdout=subprocess.PIPE, **options).stdout.strip()


def sql(text):
    run("psql", "-Xq", "-v", "ON_ERROR_STOP=1", input=text)


def at(minute):
    return f"2026-01-01T{minute // 60:02}:{minute % 60:02}:00.000000Z"


def public(number):
    return f"{number:040x}"


class Exports(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.work, self.logs, self.out = (os.path.join(folder.name, n) for n in ("work", "logs", "out"))
        os.mkdir(self.logs)
        run("git", "init", "-qb", "main", self.work)
        sql(RESET)
        self.builds = 0
        self.first = self.commit("README")
        self.push(self.first, 0)

    def git(self, *args):
        return run("git", "-C", self.work, *args)

    def commit(self, path, change_id=True):
        file = pathlib.Path(self.work, path)
        file.parent.mkdir(parents=True, exist_ok=True)
        with file.open("a") as f:
            f.write("line\n")
        self.git("add", "-A")
        self.git("commit", "-qm", "change" + ("\n\nChange-Id: I" + "1" * 40 if change_id else ""))
        return self.git("rev-parse", "HEAD")

    def push(self, commit, minute, repository="1", **more):
        payload = {"forge": "github", "forge_repo_id": repository, "branch": "main", "commit_sha": commit} | more
        sql(f"INSERT INTO work_queue (kind, dedup_key, payload, created_at) VALUES ('change', gen_random_uuid()::text, '{json.dumps(payload)}', '{at(minute)}');")

    def effect(self, commit, minute, lines, status="succeeded", name="default.publish-lib", kind="push", project=1):
        """An effect that ended at that minute with these lines in its log, None for no log."""
        self.builds += 1
        sql(f"INSERT INTO builds (project_id, number, commit_sha, branch, status) VALUES ({project}, {self.builds}, '{commit}', 'main', 'succeeded');")
        run_id = run("psql", "-XAtq", "-v", "ON_ERROR_STOP=1", input=(
            "INSERT INTO effect_runs (project_id, kind, build_id, name, status, finished_at) "
            f"SELECT {project}, '{kind}', max(id), '{name}', '{status}', '{at(minute)}' FROM builds RETURNING id;"))
        if lines is not None:
            text = "".join(f"{line}\n" for line in ["gitleaks: INF no leaks found", *lines, "effectPhase completed in 1 minute"])
            pathlib.Path(self.logs, f"{run_id}.zst").write_bytes(zstandard.ZstdCompressor().compress(text.encode()))

    def published(self, commit, minute, there, state="pushed", **more):
        self.effect(commit, minute, [f"PUBLISHED member=lib here={commit} there={public(there)} state={state}"], **more)

    def record(self):
        run(*os.environ["PROGRAM"].split(), "--repository", "acme/mono", "--member", "lib", "--path", "libs/lib",
            "--logs", self.logs, "--clone", os.path.join(self.work, ".git"), "--out", self.out, stderr=subprocess.DEVNULL)
        lines = pathlib.Path(self.out).read_text().splitlines() if os.path.exists(self.out) else []
        rows = []
        for line in lines:
            try:
                rows.append(json.loads(line))
            except ValueError:
                continue
        return rows

    def row(self, commit, there, changed, minute):
        return {"project": "lib", "source_commit": commit, "public_commit": public(there), "changed": changed, "ts": at(minute)}

    def test_a_push_that_changed_the_member_and_one_that_did_not(self):
        inside = self.commit("libs/lib/a")
        self.push(inside, 10)
        self.published(inside, 15, 1)
        beside = self.commit("libs/library/a")
        self.push(beside, 20)
        self.published(beside, 25, 1)
        self.assertEqual(self.record(), [self.row(inside, 1, True, 15), self.row(beside, 1, False, 25)])

    def test_a_push_of_several_commits_changed_what_any_of_them_touched(self):
        self.commit("libs/lib/a")
        self.git("revert", "--no-edit", "HEAD")
        last = self.commit("README")
        self.push(last, 10)
        self.published(last, 15, 1)
        self.assertEqual(self.record(), [self.row(last, 1, True, 15)])

    def test_two_pushes_exported_together(self):
        one = self.commit("libs/lib/a")
        self.push(one, 10)
        self.effect(one, 15, ["HELD member=lib why=cannot-carry here=x"], status="failed")
        two = self.commit("README")
        self.push(two, 20)
        self.assertEqual(self.record(), [])
        self.published(two, 25, 2)
        self.assertEqual(self.record(), [self.row(one, 2, True, 25), self.row(two, 2, False, 25)])

    def test_an_effect_that_was_green_and_held_the_commit_published_nothing(self):
        one = self.commit("libs/lib/a")
        self.push(one, 10)
        self.effect(one, 15, [f"HELD member=lib why=up-to here={one} would-be={public(9)} there={public(8)}; 1 commits wait"])
        self.published(one, 16, 9, state="ahead-1")
        self.effect(one, 17, None)
        self.assertEqual(self.record(), [])
        self.published(one, 30, 3, state="same")
        self.assertEqual(self.record(), [self.row(one, 3, True, 30)])

    def test_the_first_effect_that_holds_a_push_counts(self):
        one = self.commit("libs/lib/a")
        self.push(one, 10)
        two = self.commit("libs/lib/a")
        self.push(two, 11)
        self.published(two, 20, 2)
        self.published(one, 25, 2, state="behind-1")
        self.assertEqual(self.record(), [self.row(one, 2, True, 20), self.row(two, 2, True, 20)])

    def test_a_later_push_is_not_in_an_earlier_export(self):
        one = self.commit("libs/lib/a")
        self.push(one, 10)
        two = self.commit("libs/lib/a")
        self.push(two, 11)
        self.published(one, 20, 1)
        self.assertEqual(self.record(), [self.row(one, 1, True, 20)])

    def test_a_push_without_a_change_id(self):
        one = self.commit("libs/lib/a", change_id=False)
        self.push(one, 10)
        self.published(one, 15, 1)
        self.assertEqual(self.record(), [self.row(one, 1, True, 15)])

    def test_a_push_that_main_no_longer_has(self):
        gone = self.commit("libs/lib/a")
        self.push(gone, 10)
        self.git("reset", "-q", "--hard", self.first)
        kept = self.commit("libs/lib/b")
        self.push(kept, 20)
        self.published(kept, 25, 2)
        self.assertEqual(self.record(), [self.row(kept, 2, True, 25)])
        self.published(gone, 30, 1)
        self.assertEqual(self.record()[1:], [self.row(gone, 1, True, 30)])

    def test_each_push_is_written_once_and_a_cut_line_is_made_good(self):
        one = self.commit("libs/lib/a")
        self.push(one, 10)
        self.push(one, 12)
        self.published(one, 15, 1)
        want = [self.row(one, 1, True, 15)]
        self.assertEqual(self.record(), want)
        self.assertEqual(self.record(), want)
        text = pathlib.Path(self.out).read_text()
        pathlib.Path(self.out).write_text(text[:-9])
        self.assertEqual(self.record(), want)

    def test_only_pushes_to_main_of_the_repository_and_its_own_effect_count(self):
        one = self.commit("libs/lib/a")
        self.push(one, 10)
        for more in ({"pr_number": 7}, {"tag": "v1"}, {"branch": "topic"}, {"repository": "2"}):
            self.push(self.commit("libs/lib/a"), 11, **more)
        self.published(one, 12, 8, kind="check")
        self.published(one, 12, 8, name="default.publish-lib-two")
        self.published(one, 12, 8, project=2)
        self.published(one, 12, 8, status="failed")
        self.effect(one, 12, [f"  PUBLISHED member=lib here={one} there={public(8)} state=pushed"])
        self.effect(one, 12, [f"PUBLISHED member=lib-two here={one} there={public(8)} state=pushed"])
        self.assertEqual(self.record(), [])
        last = self.commit("README")
        self.push(last, 20)
        self.published(last, 25, 1)
        self.assertEqual(self.record(), [self.row(one, 1, True, 25), self.row(last, 1, True, 25)])


if __name__ == "__main__":
    unittest.main()
