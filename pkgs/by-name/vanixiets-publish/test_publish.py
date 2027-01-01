"""Tests of publish.py and secret_scan.py: the body and reference scan against fixtures, both commands against a scratch jj checkout, a local remote and fake_gh.py, and the hook against a scratch git repository."""

import fcntl
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import time
import unittest

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import publish  # noqa: E402

FIXTURES = HERE / "fixtures"
BLOCKED_COMMENT = "x = 1  # Restart it (stage 2).\n"
ADVISORY_COMMENT = "x = 1  # Tracked in PR 123.\n"
GITLEAKS_TOML = """[extend]
useDefault = true

[allowlist]
paths = ['''allowed/''']
"""
UNJUDGED_FILES = {
    "data.json": '{"a": 1}\n',
    "fix.patch": "--- a/f\n+++ b/f\n@@ -1 +1 @@\n-old\n+new\n",
    "flake.lock": '{"nodes": {}}\n',
    "model.c4": "model {}\n",
}


# In pieces, so that no scan of this repository reports it.
SECRET = "gh" + "p_" + "Kd83nVq0LzXw72PbTyRm" + "C5sHf94JuGa1NeQo"
GIT_WARNING = ("!pattern text\n", "Negative patterns are ignored in git attributes")


def gitleaks_shim(path, after):
    """Write a gitleaks that runs the real one and then the Python statements in after, which see its argv, its result and its report's path."""
    path.write_text(
        f"#!{sys.executable}\nimport json, subprocess, sys\n"
        f"argv = sys.argv[1:]\nresult = subprocess.run([{os.environ['VANIXIETS_GITLEAKS']!r}, *argv])\n"
        "report = argv[argv.index('--report-path') + 1]\n"
        f"{after}\nsys.exit(result.returncode)\n"
    )
    path.chmod(0o755)
    return str(path)


class Body(unittest.TestCase):
    def test_reflow_fixtures(self):
        cases = sorted(FIXTURES.glob("reflow-*.in"))
        self.assertEqual(len(cases), 4)
        for case in cases:
            with self.subTest(case.name):
                expected = case.with_suffix(".expect").read_text()
                self.assertEqual(publish.reflow(case.read_text()), expected)
                self.assertEqual(publish.reflow(expected), expected)

    def test_body_fixtures(self):
        cases = sorted(FIXTURES.glob("body-*.json"))
        self.assertEqual(len(cases), 2)
        for case in cases:
            with self.subTest(case.name):
                given = json.loads(case.read_text())
                self.assertEqual(
                    publish.pull_request_body(given["lead"], given["descriptions"]),
                    case.with_suffix(".expect").read_text(),
                )

    def test_subjects_only(self):
        self.assertEqual(
            publish.pull_request_body("", ["a: one\n", "b: two\n\nChange-Id: I1\n", "c: three"]),
            "### a: one\n\n### b: two\n\n### c: three\n",
        )
        self.assertEqual(publish.pull_request_body("", ["a: one\n"]), "")

    def test_foreign_references(self):
        flagged = [
            "fix(iets): work around numtide/iets#359 in eval",
            "docs: see https://github.com/zed-industries/zed/issues/58893",
            "see www.github.com/NumTide/Iets/pull/3",
            "and redirect.github.com/a/b/discussions/9",
            "Mirror of Numtide/iets!12",
        ]
        allowed = [
            "Follows https://github.com/cameronraysmith/vanixiets/pull/4548",
            "Follows CameronRaySmith/Vanixiets#4548 and #12",
            "Follows sciexp/vanixiets#4548",
            "Built from https://github.com/numtide/iets without a number",
            "flake ref github:numtide/iets#packages and nix build .#checks",
        ]
        self.assertEqual(
            publish.foreign_references("commit x", "\n".join(flagged + allowed)),
            [f"  commit x: {line}" for line in flagged],
        )


class Scratch(unittest.TestCase):
    """A jj checkout of a local remote whose main has one commit, and a change `C` on it."""

    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        self.state = self.root / "gh"
        self.state.mkdir()
        (self.state / "state").write_text("OPEN\n")
        bin_dir = self.root / "bin"
        bin_dir.mkdir()
        gh = bin_dir / "gh"
        gh.write_text(f"#!/bin/sh\nexec {sys.executable} {HERE / 'fake_gh.py'} \"$@\"\n")
        gh.chmod(0o755)
        self.real_jj = shutil.which("jj")
        key = self.root / "key"
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key], check=True)
        config = self.root / "jj.toml"
        config.write_text(
            'user.name = "Publish Test"\nuser.email = "publish@example.invalid"\n'
            f'signing.backend = "ssh"\nsigning.key = "{key}"\nsigning.behavior = "drop"\n'
        )
        self.env = {
            **os.environ,
            "HOME": str(self.root),
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "JJ_CONFIG": str(config),
            "FAKE_GH_STATE": str(self.state),
            "VANIXIETS_JJ_LOCK": str(self.root / "jj.lock"),
            "VANIXIETS_PUBLISH_LOCK": str(self.root / "publish.lock"),
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "Upstream",
            "GIT_AUTHOR_EMAIL": "upstream@example.invalid",
            "GIT_COMMITTER_NAME": "Upstream",
            "GIT_COMMITTER_EMAIL": "upstream@example.invalid",
        }
        self.bin_dir = bin_dir
        self.remote = self.root / "remote.git"
        self.run_(["git", "init", "-q", "--bare", "-b", "main", self.remote])
        self.upstream = self.root / "upstream"
        self.run_(["git", "clone", "-q", self.remote, self.upstream])
        self.upstream_commit(".gitleaks.toml", GITLEAKS_TOML, "base")
        self.upstream_commit("base.txt", "base\n", "base")
        self.upstream_commit("modules/lib/fleet-convergence.nix", "", "base")
        self.work = self.root / "work"
        self.run_(["jj", "git", "clone", "--colocate", self.remote, self.work], cwd=self.root)
        self.change = self.new_change("main@origin", "feat(x): add x\n\nThe body is\nwrapped.\n", "x.txt", "x\n")

    def run_(self, argv, cwd=None, check=True):
        result = subprocess.run([str(a) for a in argv], cwd=cwd or self.root, env=self.env, text=True, capture_output=True)
        if check and result.returncode != 0:
            self.fail(f"{argv} exited {result.returncode}: {result.stdout}{result.stderr}")
        return result

    def jj(self, *args):
        return self.run_(["jj", *args], cwd=self.work).stdout

    def commit_of(self, revset):
        return self.jj("log", "-r", revset, "--no-graph", "-T", "commit_id").strip()

    def upstream_commit(self, name, content, message):
        (self.upstream / name).parent.mkdir(parents=True, exist_ok=True)
        (self.upstream / name).write_text(content)
        self.run_(["git", "add", name], cwd=self.upstream)
        self.run_(["git", "commit", "-q", "-m", message], cwd=self.upstream)
        self.run_(["git", "push", "-q", "origin", "HEAD:main"], cwd=self.upstream)

    def new_change(self, parent, message, name, content):
        self.jj("new", parent, "-m", message)
        (self.work / name).write_text(content)
        self.jj("new")
        return self.jj("log", "-r", "@-", "--no-graph", "-T", "change_id").strip()

    def publish(self, *args, check=False):
        return self.run_([sys.executable, HERE / "publish.py", "publish", *args], cwd=self.work, check=check)

    def remote_branch(self, name):
        out = self.run_(["git", "ls-remote", "--heads", self.remote, f"refs/heads/{name}"]).stdout.split()
        return out[0] if out else None

    def gh_calls(self):
        calls = self.state / "calls.jsonl"
        return [json.loads(line) for line in calls.read_text().splitlines()] if calls.exists() else []


class Publish(Scratch):
    def test_rebases_signs_pushes_the_resolved_commit_and_enqueues(self):
        self.upstream_commit("main.txt", "moved\n", "main moved")
        result = self.publish(self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 0, result.stderr)
        sha = self.commit_of(self.change)
        self.assertEqual(self.remote_branch("feature"), sha)
        self.assertEqual(self.commit_of(f"{self.change}-"), self.commit_of("main@origin"))
        self.assertIn("gpgsig", self.run_(["git", "cat-file", "-p", sha], cwd=self.work).stdout)
        self.assertEqual((self.state / "body.md").read_text(), "The body is wrapped.\n")
        calls = self.gh_calls()
        self.assertIn(["pr", "merge", "7", "--auto", "--rebase", "--match-head-commit", sha], calls)
        self.assertIn("PR=7 https://example.invalid/pull/7", result.stdout)
        self.assertIn("ENQUEUED", result.stdout)
        self.assertNotIn("MERGED", result.stdout)

    def test_hold_opens_without_enqueueing(self):
        result = self.publish("--hold", self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([c[1] for c in self.gh_calls()], ["view", "create", "view"])

    def test_wait_returns_on_merged(self):
        (self.state / "state").write_text("MERGED\n")
        result = self.publish("--wait", self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(result.stdout.endswith("ENQUEUED\nMERGED\n"), result.stdout)

    def test_wait_stops_on_a_failed_required_check_and_disables_auto_merge(self):
        (self.state / "checks.json").write_text(json.dumps([
            {"name": "nixbot/nix-eval", "bucket": "pass", "link": "https://example.invalid/eval"},
            {"name": "nixbot/nix-build", "bucket": "fail", "link": "https://example.invalid/build"},
            {"name": "nixbot/effects", "bucket": "pending", "link": "https://example.invalid/effects"},
        ]))
        result = self.publish("--wait", self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 1)
        self.assertIn("CHECK_FAILED", result.stderr)
        self.assertIn("nixbot/nix-build https://example.invalid/build", result.stderr)
        self.assertNotIn("nixbot/effects", result.stderr)
        self.assertIn(["pr", "merge", "7", "--disable-auto"], self.gh_calls())

    def test_skipped_and_pending_checks_are_not_failures(self):
        checks = [
            {"name": "a", "bucket": "skipping", "link": "l"},
            {"name": "b", "bucket": "pending", "link": "l"},
            {"name": "c", "bucket": "pass", "link": "l"},
            {"name": "d", "bucket": "cancel", "link": "l"},
        ]
        self.assertEqual(publish.failed_checks(json.dumps(checks)), ["d l"])
        self.assertEqual(publish.failed_checks(""), [])

    def test_lead_comes_first(self):
        lead = self.root / "lead.md"
        lead.write_text("Lead\nparagraph.\n")
        result = self.publish("--hold", self.change, "feature", "feat(x): add x", lead)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.state / "body.md").read_text(), "Lead paragraph.\n\nThe body is wrapped.\n")

    def test_conflict_stops_before_pushing(self):
        self.upstream_commit("x.txt", "other\n", "main writes x")
        result = self.publish(self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 1)
        self.assertIn("CONFLICT", result.stderr)
        self.assertIsNone(self.remote_branch("feature"))
        self.assertEqual(self.gh_calls(), [])

    def test_own_repository_is_refused_whatever_form_its_address_has(self):
        for address in (
            "git@github.com:cameronraysmith/vanixiets.git",
            "https://github.com/CameronRaySmith/vanixiets",
            "https://github.com/sciexp/vanixiets.git",
        ):
            with self.subTest(address):
                self.run_(["git", "remote", "set-url", "origin", address], cwd=self.work)
                result = self.publish("--hold", self.change, "feature", "feat(x): add x")
                self.assertEqual(result.returncode, 1)
                self.assertIn("sciexp/orbifold", result.stderr)
                self.assertEqual(len(result.stderr.splitlines()), 1, result.stderr)
                self.assertIsNone(self.remote_branch("feature"))
                self.assertEqual(self.gh_calls(), [])

    def test_foreign_reference_stops_before_pushing(self):
        change = self.new_change("main@origin", "fix(y): work around numtide/iets#359\n", "y.txt", "y\n")
        result = self.publish(change, "feature", "fix(y): work around it")
        self.assertEqual(result.returncode, 1)
        self.assertIn("FOREIGN_REFERENCE", result.stderr)
        self.assertIn(": fix(y): work around numtide/iets#359", result.stderr)
        self.assertIsNone(self.remote_branch("feature"))
        self.assertEqual(self.gh_calls(), [])

    def test_change_rewritten_after_resolving_stops_before_pushing(self):
        shim = self.bin_dir / "jj"
        shim.write_text(
            "#!/bin/sh\n"
            f'"{self.real_jj}" "$@"; status=$?\n'
            f'case "$*" in *"-T description"*) [ -e "{self.root}/rewritten" ] || {{ touch "{self.root}/rewritten"; '
            f'"{self.real_jj}" describe -r {self.change} -m "feat(x): rewritten" >/dev/null 2>&1; }};; esac\n'
            'exit "$status"\n'
        )
        shim.chmod(0o755)
        result = self.publish(self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"CHANGED {self.change}", result.stderr)
        self.assertIsNone(self.remote_branch("feature"))
        self.assertEqual(self.gh_calls(), [])

    def test_published_branch_fast_forwards_without_rebasing_or_a_second_pull_request(self):
        self.assertEqual(self.publish("--hold", self.change, "feature", "feat(x): add x").returncode, 0)
        first = self.commit_of(self.change)
        self.upstream_commit("main.txt", "moved\n", "main moved")
        top = self.new_change(self.change, "feat(x): more x\n", "x2.txt", "x2\n")
        result = self.publish("--hold", top, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.commit_of(self.change), first)
        self.assertEqual(self.remote_branch("feature"), self.commit_of(top))
        self.assertEqual([c[1] for c in self.gh_calls()].count("create"), 1)

    def test_published_branch_never_rewritten(self):
        self.upstream_commit("other.txt", "other\n", "other")
        self.run_(["git", "push", "-q", "origin", "HEAD:refs/heads/feature"], cwd=self.upstream)
        result = self.publish(self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 1)
        self.assertIn("NOT_FAST_FORWARD", result.stderr)
        self.assertEqual(self.gh_calls(), [])

    def test_signing_failure_stops_before_pushing(self):
        (self.root / "key").unlink()
        result = self.publish(self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 1)
        self.assertIn("SIGN_FAILED", result.stderr)
        self.assertIsNone(self.remote_branch("feature"))

    def remote_refs(self):
        return self.run_(["git", "ls-remote", self.remote]).stdout

    def test_comment_gate_blocks_before_anything_is_pushed(self):
        change = self.new_change("main@origin", "feat(y): add y\n", "y.py", BLOCKED_COMMENT)
        before = self.remote_refs()
        result = self.publish(change, "feature", "feat(y): add y")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"COMMENT_GATE_BLOCKED {self.commit_of(change)[:12]} feat(y): add y\ny.py:1: B-ID: ", result.stderr)
        self.assertEqual(self.remote_refs(), before)
        self.assertEqual(self.gh_calls(), [])

    def test_prose_gate_blocks_before_anything_is_pushed(self):
        change = self.new_change("main@origin", "docs: add y\n", "y.md", "It is a robust parser.\n")
        before = self.remote_refs()
        result = self.publish(change, "feature", "docs: add y")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"PROSE_GATE_BLOCKED {self.commit_of(change)[:12]} docs: add y\ny.md:1: Prose.Overused: ", result.stderr)
        self.assertEqual(self.remote_refs(), before)
        self.assertEqual(self.gh_calls(), [])

    def test_both_gates_report_in_one_run(self):
        change = self.new_change("main@origin", "feat(y): add y\n", "y.py", "x = 1  # A robust restart (stage 2).\n")
        result = self.publish(change, "feature", "feat(y): add y")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("COMMENT_GATE_BLOCKED ", result.stderr)
        self.assertIn("PROSE_GATE_BLOCKED ", result.stderr)

    def test_comment_gate_passes_a_clean_comment(self):
        change = self.new_change("main@origin", "feat(y): add y\n", "y.py", "x = 1  # The socket opens late.\n")
        result = self.publish("--hold", change, "feature", "feat(y): add y")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("comment gate", result.stderr)
        self.assertEqual(self.remote_branch("feature"), self.commit_of(change))

    def test_comment_gate_prints_an_advisory_finding_and_publishes(self):
        change = self.new_change("main@origin", "feat(y): add y\n", "y.py", ADVISORY_COMMENT)
        result = self.publish("--hold", change, "feature", "feat(y): add y")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"comment gate advisory in {self.commit_of(change)[:12]} feat(y): add y:\ny.py:1: B-TRACKER: ", result.stderr)
        self.assertEqual(self.remote_branch("feature"), self.commit_of(change))

    def test_comment_gate_lets_through_files_it_cannot_judge(self):
        self.jj("new", "main@origin", "-m", "feat(y): add data\n")
        for name, content in UNJUDGED_FILES.items():
            (self.work / name).write_text(content)
        self.jj("new")
        change = self.jj("log", "-r", "@-", "--no-graph", "-T", "change_id").strip()
        result = self.publish("--hold", change, "feature", "feat(y): add data")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(
            f"comment gate advisory in {self.commit_of(change)[:12]} feat(y): add data:\ncomment-gate: not judged: "
            "data.json (excluded by its extension), fix.patch (excluded by its extension), "
            "flake.lock (excluded by its extension), model.c4 (unknown file type)\n",
            result.stderr,
        )
        self.assertEqual(self.remote_branch("feature"), self.commit_of(change))

    def test_comment_gate_names_the_blocked_commit(self):
        top = self.new_change(self.change, "feat(y): add y\n", "y.py", BLOCKED_COMMENT)
        before = self.remote_refs()
        result = self.publish(top, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"COMMENT_GATE_BLOCKED {self.commit_of(top)[:12]} feat(y): add y\n", result.stderr)
        self.assertNotIn(f"COMMENT_GATE_BLOCKED {self.commit_of(self.change)[:12]}", result.stderr)
        self.assertEqual(self.remote_refs(), before)

    def test_comment_gate_judges_every_commit_not_only_the_tip(self):
        first = self.new_change("main@origin", "feat(y): add y\n", "y.py", BLOCKED_COMMENT)
        top = self.new_change(first, "feat(z): add z\n", "z.txt", "z\n")
        before = self.remote_refs()
        result = self.publish(top, "feature", "feat(y): add y and z")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"COMMENT_GATE_BLOCKED {self.commit_of(first)[:12]} feat(y): add y\n", result.stderr)
        self.assertEqual(self.remote_refs(), before)

    def test_comment_gate_that_cannot_finish_stops(self):
        gate = self.bin_dir / "failing-gate"
        gate.write_text("#!/bin/sh\necho 'comment-gate: could not complete: uncomment crashed' >&2\nexit 2\n")
        gate.chmod(0o755)
        self.env["VANIXIETS_COMMENT_GATE"] = str(gate)
        before = self.remote_refs()
        result = self.publish(self.change, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn(f"COMMENT_GATE_FAILED {self.commit_of(self.change)[:12]} feat(x): add x: exit 2: comment-gate: could not complete: uncomment crashed", result.stderr)
        self.assertEqual(self.remote_refs(), before)
        self.assertEqual(self.gh_calls(), [])

    def test_refuses_in_a_directory_of_another_repository(self):
        inside = self.work / "platform" / "vanixiets"
        (inside / "modules" / "lib").mkdir(parents=True)
        (inside / "modules" / "lib" / "fleet-convergence.nix").touch()
        before = self.remote_refs()
        for command, *args in (["publish", self.change, "feature", "feat(x): add x"], ["rebuild-join", self.change]):
            result = self.run_([sys.executable, HERE / "publish.py", command, *args], cwd=inside, check=False)
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertTrue(result.stderr.startswith(f"{command}: refused, nothing was done: "), result.stderr)
        self.assertEqual(self.remote_refs(), before)
        self.assertEqual(self.gh_calls(), [])

    def assert_refused(self, result, *lines):
        self.assertEqual(result.returncode, 1, result.stderr)
        for line in lines:
            if isinstance(line, tuple):
                line = f"SECRET_FOUND {self.commit_of(line[0])[:12]} {line[1]}"
            self.assertIn(line, result.stderr)
        self.assertNotIn(SECRET, result.stdout + result.stderr)
        self.assertEqual(self.remote_refs(), self.refs_before)
        self.assertEqual(self.gh_calls(), [])

    def publish_refused(self, *args, lines):
        """Expect a refusal with each of lines, where (change, place) stands for a finding in the change as publish signed it."""
        self.refs_before = self.remote_refs()
        self.assert_refused(self.publish(*args), *lines)

    def test_secret_in_one_commit_of_three_blocks_before_anything_is_pushed(self):
        middle = self.new_change(self.change, "feat(y): add y\n", "y.txt", f"a\nt = {SECRET}\n")
        top = self.new_change(middle, "feat(z): add z\n", "z.txt", "z\n")
        found = (middle, "y.txt:2: github-pat\n")
        self.publish_refused("--hold", top, "feature", "feat(x): add x", lines=[found])
        self.publish_refused(top, "feature", "feat(x): add x", lines=[found])

    def test_secret_added_and_removed_again_is_found(self):
        added = self.new_change(self.change, "feat(y): add y\n", "y.txt", f"{SECRET}\n")
        top = self.new_change(added, "fix(y): clear y\n", "y.txt", "y\n")
        self.publish_refused(top, "feature", "feat(x): add x", lines=[(added, "y.txt:1: ")])

    def test_secret_in_a_commit_message_is_found_and_not_printed(self):
        subject = self.new_change(self.change, f"feat(y): add {SECRET}\n", "y.txt", "y\n")
        top = self.new_change(subject, f"feat(z): add z\n\nSee numtide/iets#359 and {SECRET}\n", "z.txt", "z\n")
        self.publish_refused(top, "feature", "feat(x): add x", lines=[
            (subject, "message:1: "), (top, "message:3: "),
        ])

    def test_secret_in_the_title_or_the_lead_is_found(self):
        self.publish_refused(self.change, "feature", f"feat(x): {SECRET}", lines=["SECRET_FOUND title message:1: "])
        lead = self.root / "lead.md"
        lead.write_text(f"Lead\n{SECRET}\n")
        self.publish_refused(self.change, "feature", "feat(x): add x", lead, lines=["SECRET_FOUND pull-request body message:1: "])

    def test_secret_only_in_a_merge_commit_is_found(self):
        other = self.new_change("main@origin", "feat(y): add y\n", "y.txt", "y\n")
        self.jj("new", self.change, other, "-m", "merge x and y\n")
        (self.work / "x.txt").write_text(f"{SECRET}\n")
        self.jj("new")
        merge = self.jj("log", "-r", "@-", "--no-graph", "-T", "change_id").strip()
        self.publish_refused(merge, "feature", "feat(x): add x", lines=[(merge, "x.txt:1: ")])

    def test_secret_beside_a_git_warning_is_found(self):
        attributes, warning = GIT_WARNING
        (self.work / ".git" / "info").mkdir(exist_ok=True)
        (self.work / ".git" / "info" / "attributes").write_text(attributes)
        self.run_(["git", "config", "notes.displayRef", "refs/notes/absent"], cwd=self.work)
        change = self.new_change("main@origin", "feat(y): add y\n", "y.txt", f"{SECRET}\n")
        log = self.run_(["git", "log", "-p", "-1", self.commit_of(change)], cwd=self.work)
        self.assertIn(warning, log.stderr)
        self.assertIn("notes ref refs/notes/absent is invalid", log.stderr)
        self.publish_refused(change, "feature", "feat(y): add y", lines=["y.txt:1: github-pat"])

    def test_missing_gitleaks_stops(self):
        self.env["VANIXIETS_GITLEAKS"] = str(self.root / "absent")
        self.publish_refused(self.change, "feature", "feat(x): add x", lines=["SECRET_SCAN_FAILED "])

    def test_failing_gitleaks_stops(self):
        self.env["VANIXIETS_GITLEAKS"] = gitleaks_shim(self.root / "gitleaks", "sys.exit(1)")
        self.publish_refused(self.change, "feature", "feat(x): add x", lines=["SECRET_SCAN_FAILED gitleaks exited 1"])

    def test_a_commit_the_scan_was_not_given_stops(self):
        top = self.new_change(self.change, "feat(y): add y\n", "y.txt", "y\n")
        shim = self.bin_dir / "jj"
        shim.write_text(
            "#!/bin/sh\n"
            f'case "$*" in *--reversed*) "{self.real_jj}" "$@" | tail -n 1;; *) exec "{self.real_jj}" "$@";; esac\n'
        )
        shim.chmod(0o755)
        self.publish_refused(top, "feature", "feat(x): add x", lines=["SECRET_SCAN_FAILED scanned 1 commits, but the push carries 2; nothing pushed"])

    def test_clean_stack_is_scanned_and_published(self):
        middle = self.new_change(self.change, "feat(y): add y\n", "y.txt", "y\n")
        top = self.new_change(middle, "feat(z): add z\n", "z.txt", "z\n")
        result = self.publish(top, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("secret scan: 3 of 3 commits scanned, no secret found\npushed feature at ", result.stdout)
        self.assertEqual(self.remote_branch("feature"), self.commit_of(top))

    def test_allowed_line_and_path_are_published(self):
        self.jj("new", "main@origin", "-m", "feat(y): add y\n")
        (self.work / "y.txt").write_text(f"t = {SECRET}  # gitleaks:allow\n")
        (self.work / "allowed").mkdir()
        (self.work / "allowed" / "z.txt").write_text(f"{SECRET}\n")
        self.jj("new")
        change = self.jj("log", "-r", "@-", "--no-graph", "-T", "change_id").strip()
        result = self.publish("--hold", change, "feature", "feat(y): add y")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"secret scan skipped in {self.commit_of(change)[:12]} (path is on the allowlist): allowed/z.txt\n", result.stdout)

    def test_a_new_pull_request_says_that_the_scan_configuration_changes(self):
        changed = self.new_change(self.change, "chore: allow a path\n", ".gitleaks.toml", GITLEAKS_TOML + "# more\n")
        top = self.new_change(changed, "chore: allow it no longer\n", ".gitleaks.toml", GITLEAKS_TOML)
        result = self.publish("--hold", top, "feature", "feat(x): add x")
        self.assertEqual(result.returncode, 0, result.stderr)
        body = (self.state / "body.md").read_text()
        self.assertTrue(body.startswith(f"{publish.CONFIG_NOTE}\n\n### feat(x): add x\n"), body)
        self.assertEqual(self.publish("--print-body", top).stdout, body)

    def test_an_open_pull_request_says_that_the_scan_configuration_changes(self):
        self.assertEqual(self.publish("--hold", self.change, "feature", "feat(x): add x").returncode, 0)
        top = self.new_change(self.change, "chore: allow a path\n", ".gitleaks.toml", GITLEAKS_TOML + "# more\n")
        for _ in range(2):
            result = self.publish("--hold", top, "feature", "feat(x): add x")
            self.assertEqual(result.returncode, 0, result.stderr)
            body = (self.state / "body.md").read_text()
            self.assertEqual(body.strip(), f"{publish.CONFIG_NOTE}\n\nThe body is wrapped.")
        self.assertEqual([c[1] for c in self.gh_calls()].count("edit"), 1)

    def test_waits_for_the_checkout_lock(self):
        with open(self.env["VANIXIETS_JJ_LOCK"], "a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            waiting = subprocess.Popen(
                [sys.executable, HERE / "publish.py", "publish", "--print-body", self.change],
                cwd=self.work, env=self.env, text=True, stdout=subprocess.PIPE,
            )
            time.sleep(1)
            self.assertIsNone(waiting.poll())
        self.assertEqual(waiting.communicate(timeout=30)[0], "The body is wrapped.\n")

    def test_publishes_serialise_on_the_publish_lock(self):
        with open(self.env["VANIXIETS_PUBLISH_LOCK"], "a+") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            lock.truncate(0)
            lock.write("4242\n")
            lock.flush()
            waiting = subprocess.Popen(
                [sys.executable, HERE / "publish.py", "publish", "--hold", self.change, "feature", "feat(x): add x"],
                cwd=self.work, env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            )
            time.sleep(2)
            self.assertIsNone(waiting.poll())
            self.assertIsNone(self.remote_branch("feature"))
        out, err = waiting.communicate(timeout=60)
        self.assertEqual(waiting.returncode, 0, err)
        self.assertIn("waiting for the publishing lock held by pid 4242", err)
        self.assertEqual(self.remote_branch("feature"), self.commit_of(self.change))

    def test_a_publish_waiting_for_its_merge_releases_the_publish_lock(self):
        first = subprocess.Popen(
            [sys.executable, HERE / "publish.py", "publish", "--wait", self.change, "feature", "feat(x): add x"],
            cwd=self.work, env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        self.addCleanup(first.communicate)
        self.addCleanup(first.kill)
        for line in first.stdout:
            if line == "ENQUEUED\n":
                break
        else:
            self.fail(f"the first publish exited {first.wait()} before enqueueing: {first.stderr.read()}")
        other = self.new_change("main@origin", "feat(y): add y\n", "y.txt", "y\n")
        second = subprocess.Popen(
            [sys.executable, HERE / "publish.py", "publish", "--hold", other, "other", "feat(y): add y"],
            cwd=self.work, env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        )
        try:
            err = second.communicate(timeout=30)[1]
        except subprocess.TimeoutExpired:
            second.kill()
            second.communicate()
            self.fail("the second publish waited for the publishing lock while the first waited for its merge")
        self.assertEqual(second.returncode, 0, err)
        self.assertNotIn("waiting for the publishing lock", err)
        self.assertEqual(self.remote_branch("other"), self.commit_of(other))
        self.assertIsNone(first.poll())

    def test_rebuild_join_takes_the_publish_lock(self):
        with open(self.env["VANIXIETS_PUBLISH_LOCK"], "a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            waiting = subprocess.Popen(
                [sys.executable, HERE / "publish.py", "rebuild-join", "--no-restack", "@-"],
                cwd=self.work, env=self.env, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            )
            time.sleep(2)
            self.assertIsNone(waiting.poll())
        waiting.communicate(timeout=60)


class StagedScan(unittest.TestCase):
    """The commit hook against a git repository with one commit."""

    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        self.work = self.root / "work"
        self.env = {
            **os.environ,
            "HOME": str(self.root),
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "Hook Test",
            "GIT_AUTHOR_EMAIL": "hook@example.invalid",
            "GIT_COMMITTER_NAME": "Hook Test",
            "GIT_COMMITTER_EMAIL": "hook@example.invalid",
        }
        self.git("init", "-q", str(self.work), cwd=self.root)
        self.stage(".gitleaks.toml", GITLEAKS_TOML)
        self.stage("kept.txt", "one\ntwo\nthree\n")
        self.git("commit", "-q", "-m", "base")

    def git(self, *args, cwd=None):
        return subprocess.run(["git", *args], cwd=cwd or self.work, env=self.env, text=True, capture_output=True, check=True)

    def stage(self, name, content):
        (self.work / name).write_text(content)
        self.git("add", name)

    def hook(self):
        result = subprocess.run([sys.executable, HERE / "secret_scan.py"], cwd=self.work, env=self.env, text=True, capture_output=True)
        self.assertNotIn(SECRET, result.stdout + result.stderr)
        return result

    def assert_found(self, *places):
        result = self.hook()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(result.stderr, "".join(f"SECRET_FOUND {place}: github-pat\n" for place in places))

    def test_secret_beside_a_git_warning_is_found(self):
        attributes, warning = GIT_WARNING
        self.stage(".gitattributes", attributes)
        self.stage("kept.txt", f"one\ntwo\nthree\nfour\nt = {SECRET}\n")
        self.assertIn(warning, self.git("diff-index", "--cached", "-p", "HEAD").stderr)
        self.assert_found("kept.txt:5")

    def test_clean_index_passes_and_only_staged_content_is_judged(self):
        self.stage("kept.txt", "one\ntwo\nthree\nfour\n")
        (self.work / "kept.txt").write_text(SECRET)
        result = self.hook()
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "", ""))

    def test_nothing_staged_passes(self):
        self.assertEqual(self.hook().returncode, 0)

    def test_first_commit_is_judged(self):
        self.git("update-ref", "-d", "HEAD")
        self.stage("new.txt", f"{SECRET}\n")
        self.assert_found("new.txt:1")

    def test_secret_in_a_file_git_takes_for_binary_is_found(self):
        self.stage(".gitattributes", "*.dat -diff\n")
        self.stage("a.dat", f"%PDF-1.7\n\0\n{SECRET}\n")
        self.assert_found("a.dat:3")

    def test_changed_file_type_is_judged(self):
        (self.work / "kept.txt").unlink()
        (self.work / "kept.txt").symlink_to("base")
        self.git("add", "kept.txt")
        self.git("commit", "-q", "-m", "link")
        (self.work / "kept.txt").unlink()
        self.stage("kept.txt", f"{SECRET}\n")
        self.stage("later.txt", f"{SECRET}\n")
        self.assert_found("kept.txt:1", "later.txt:1")

    def test_secret_across_two_pieces_of_a_long_line_is_found(self):
        # gitleaks alone cuts this file 125 kB in, inside the token.
        self.stage("long.json", "." * 124_980 + f" {SECRET} " + "." * 200_000)
        self.assert_found("long.json:1")

    def test_a_large_commit_passes_and_a_secret_in_it_is_found_wherever_it_lies(self):
        def lines(size):
            return ("some text\n" * (size // 10 + 1))[:size]
        self.stage("package-lock.json", lines(400_000))
        self.assertEqual(self.hook().returncode, 0)
        for at in (100, 79_990, 85_000, 89_960, 89_980, 350_000):
            self.stage("package-lock.json", lines(at) + f"\n{SECRET}\n" + lines(400_000 - at))
            self.assertEqual(self.hook().returncode, 1, at)

    def test_line_marked_as_allowed_passes(self):
        self.stage("a.txt", f"t = {SECRET}  # gitleaks:allow\n")
        self.assertEqual(self.hook().returncode, 0)

    def test_an_error_line_with_the_usual_exit_status_stops(self):
        self.env["VANIXIETS_GITLEAKS"] = gitleaks_shim(
            self.root / "gitleaks", "print('9:19PM ERR error=\"stderr is not empty\"', file=sys.stderr)"
        )
        result = self.hook()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("SECRET_SCAN_FAILED gitleaks reported an error: ", result.stderr)

    def test_a_text_missing_from_the_report_stops(self):
        self.env["VANIXIETS_GITLEAKS"] = gitleaks_shim(self.root / "gitleaks", "open(report, 'w').write('[]')")
        result = self.hook()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertIn("SECRET_SCAN_FAILED gitleaks did not report the token planted in message of the index: ", result.stderr)

    def test_a_file_skipped_for_another_reason_than_its_path_stops(self):
        # gitleaks skips the path although the pattern is not in the file.
        self.stage(".gitleaks.toml", """[extend]
useDefault = true

[[allowlists]]
condition = "AND"
paths = ['''both/''']
regexes = ['''^absent$''']
""")
        (self.work / "both").mkdir()
        self.stage("both/a.txt", "harmless\n")
        result = self.hook()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("SECRET_SCAN_FAILED gitleaks did not report the token planted in both/a.txt of the index: ", result.stderr)

    def test_a_configuration_that_disables_the_rule_of_the_token_stops(self):
        self.stage(".gitleaks.toml", '[extend]\nuseDefault = true\ndisabledRules = ["github-pat"]\n')
        result = self.hook()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("SECRET_SCAN_FAILED gitleaks did not report the token planted in ", result.stderr)

    def test_a_configuration_that_allows_the_token_stops(self):
        self.stage(".gitleaks.toml", "[extend]\nuseDefault = true\n\n[allowlist]\nregexes = ['''^gh''']\n")
        result = self.hook()
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("SECRET_SCAN_FAILED gitleaks exited 0, not 10 for the planted tokens", result.stderr)

    def test_a_listed_path_that_gitleaks_reads_is_judged(self):
        # gitleaks matches ^ against a path with a directory in front.
        self.stage(".gitleaks.toml", "[extend]\nuseDefault = true\n\n[allowlist]\npaths = ['''^kept''']\n")
        self.stage("kept.txt", f"{SECRET}\n")
        self.assert_found("kept.txt:1")

    def test_only_paths_the_repository_allows_are_left_out(self):
        # gitleaks' defaults allow the names of lock files and images.
        (self.work / "allowed").mkdir()
        for name in ("allowed/a.txt", "package-lock.json", "yarn.lock", "b.png"):
            self.stage(name, f"{SECRET}\n")
        self.assertEqual(self.hook().stdout.splitlines(), ["not scanned (path is on the allowlist): allowed/a.txt"])
        self.assert_found("b.png:1", "package-lock.json:1", "yarn.lock:1")

    def test_secret_in_a_file_named_like_an_archive_is_found(self):
        names = ["a.tar.xz.sha256", "b.browser.ts", "c.ZIP", *(f"d.{suffix}" for suffix in ("7z", "bz2", "gz", "lz", "lz4", "mz", "rar", "s2", "sz", "zst", "zz"))]
        for name in names:
            self.stage(name, f"{SECRET}\n")
        self.assert_found(*(f"{name}:1" for name in sorted(names)))

    def test_without_a_configuration_the_hook_stops(self):
        self.git("rm", "-q", ".gitleaks.toml")
        result = self.hook()
        self.assertEqual(result.returncode, 1)
        self.assertIn("SECRET_SCAN_FAILED git cat-file", result.stderr)


class TreeScan(unittest.TestCase):
    """The scan of every file of a directory, as the flake's gitleaks check runs it."""

    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        self.write(".gitleaks.toml", GITLEAKS_TOML)
        self.write("sub/empty.txt", "")

    def write(self, name, content):
        (self.root / name).parent.mkdir(exist_ok=True)
        (self.root / name).write_text(content)

    def scan(self):
        result = subprocess.run([sys.executable, HERE / "secret_scan.py", "--tree", self.root], text=True, capture_output=True)
        self.assertNotIn(SECRET, result.stdout + result.stderr)
        return result

    def test_every_file_is_scanned(self):
        self.write("sub/x.browser.ts", f"one\nt = {SECRET}\n")
        self.write("sub/long.json", "." * 124_980 + f" {SECRET} " + "." * 200_000)
        self.write("allowed/a.txt", SECRET)
        (self.root / "link").symlink_to(SECRET)
        result = self.scan()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(sorted(result.stderr.splitlines()), [f"SECRET_FOUND {place}: github-pat" for place in ("link:1", "sub/long.json:1", "sub/x.browser.ts:2")])

    def test_clean_tree_passes(self):
        self.assertEqual(self.scan().returncode, 0)

    def test_an_ignored_finding_passes_and_its_neighbour_does_not(self):
        self.write("sub/a.txt", f"{SECRET}\n{SECRET}\n")
        self.write(".gitleaksignore", f"# known\nsub/a.txt:github-pat:1\n{'0' * 40}:sub/a.txt:github-pat:2\n")
        result = self.scan()
        self.assertEqual(result.returncode, 1, result.stderr)
        self.assertEqual(result.stderr, "SECRET_FOUND sub/a.txt:2: github-pat\n")


class RebuildJoin(Scratch):
    def test_drops_landed_chains_and_counts_the_rest(self):
        other = self.new_change("main@origin", "feat(y): add y\n", "y.txt", "y\n")
        self.jj("new", "--no-edit", self.change, other, "main@origin", "-m", "join N=2")
        join = self.jj("log", "-r", f"children({self.change}) & children({other})", "--no-graph", "-T", "change_id").strip()
        self.run_(["git", "push", "-q", "origin", f"{self.commit_of(self.change)}:refs/heads/main"], cwd=self.work)
        result = self.run_([sys.executable, HERE / "publish.py", "rebuild-join", join], cwd=self.work)
        self.assertEqual(result.stdout, "join N=1\n")
        parents = set(self.jj("log", "-r", f"parents({join})", "--no-graph", "-T", 'commit_id ++ "\\n"').split())
        self.assertEqual(parents, {self.commit_of(other)})
        self.assertEqual(self.commit_of(f"{other}-"), self.commit_of("main@origin"))
        self.assertEqual(self.jj("log", "-r", join, "--no-graph", "-T", "description"), "join N=1\n")

    def join_of_two_chains(self, other_file="y.txt"):
        top = self.new_change(self.change, "feat(x): more x\n", "x2.txt", "x2\n")
        other = self.new_change("main@origin", "feat(y): add y\n", other_file, "y\n")
        self.jj("new", "--no-edit", top, other, "main@origin", "-m", "join N=2")
        join = self.jj("log", "-r", f"children({top}) & children({other})", "--no-graph", "-T", "change_id").strip()
        self.jj("new", join)
        return top, other, join

    def working_copy(self):
        return self.jj("log", "-r", "@ | @-", "--no-graph", "-T", 'change_id ++ "\\n"').split()

    def rebuild_join(self, *args):
        return self.run_([sys.executable, HERE / "publish.py", "rebuild-join", *args], cwd=self.work, check=False)

    def test_restacks_every_chain_onto_the_new_main(self):
        top, other, join = self.join_of_two_chains()
        self.upstream_commit("main.txt", "moved\n", "main moved")
        result = self.rebuild_join(join)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, "join N=2\n")
        main = self.commit_of("main@origin")
        self.assertEqual(self.commit_of(f"{self.change}-"), main)
        self.assertEqual(self.commit_of(f"{top}-"), self.commit_of(self.change))
        self.assertEqual(self.commit_of(f"{other}-"), main)
        parents = set(self.jj("log", "-r", f"parents({join})", "--no-graph", "-T", 'commit_id ++ "\\n"').split())
        self.assertEqual(parents, {self.commit_of(top), self.commit_of(other)})

    def test_keeps_the_working_copy_on_the_join(self):
        top, other, join = self.join_of_two_chains()
        at, parent = self.working_copy()
        self.assertEqual(parent, join)
        self.upstream_commit("main.txt", "moved\n", "main moved")
        self.assertEqual(self.rebuild_join(join).returncode, 0)
        self.assertEqual(self.working_copy(), [at, join])

    def test_divergent_change_stops_before_rebasing(self):
        top, other, join = self.join_of_two_chains()
        base = self.commit_of("main@origin")
        operation = self.jj("op", "log", "-n", "1", "--no-graph", "-T", "id").strip()
        self.jj("describe", "-r", other, "-m", "feat(y): add y, one way\n")
        self.jj("--at-op", operation, "describe", "-r", other, "-m", "feat(y): add y, another way\n")
        self.upstream_commit("main.txt", "moved\n", "main moved")
        result = self.rebuild_join(join)
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"DIVERGENT {other}", result.stderr)
        self.assertEqual(self.commit_of(f"{self.change}-"), base)

    def test_conflicting_chain_stops_with_its_change_id(self):
        top, other, join = self.join_of_two_chains(other_file="main.txt")
        self.upstream_commit("main.txt", "moved\n", "main moved")
        result = self.rebuild_join(join)
        self.assertEqual(result.returncode, 1)
        self.assertIn("CONFLICT", result.stderr)
        self.assertIn(f"{other} feat(y): add y", result.stderr)
        self.assertNotIn(self.change, result.stderr)

    def test_no_restack_leaves_chains_on_their_base(self):
        top, other, join = self.join_of_two_chains()
        base = self.commit_of("main@origin")
        self.upstream_commit("main.txt", "moved\n", "main moved")
        result = self.rebuild_join("--no-restack", join)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.commit_of(f"{self.change}-"), base)
        self.assertEqual(self.commit_of(f"{other}-"), base)
        self.assertEqual(result.stdout, "join N=2\n")

    def test_skips_a_chain_pushed_but_not_on_main(self):
        top, other, join = self.join_of_two_chains()
        self.run_(["git", "push", "-q", "origin", f"{self.commit_of(other)}:refs/heads/pushed"], cwd=self.work)
        self.jj("git", "fetch")
        pushed = self.commit_of(other)
        self.upstream_commit("main.txt", "moved\n", "main moved")
        result = self.rebuild_join(join)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"skipped {other} feat(y): add y", result.stdout)
        self.assertTrue(result.stdout.endswith("join N=2\n"), result.stdout)
        self.assertEqual(self.commit_of(other), pushed)
        main = self.commit_of("main@origin")
        self.assertEqual(self.commit_of(f"{self.change}-"), main)
        parents = set(self.jj("log", "-r", f"parents({join})", "--no-graph", "-T", 'commit_id ++ "\\n"').split())
        self.assertEqual(parents, {self.commit_of(top), pushed})


if __name__ == "__main__":
    unittest.main(verbosity=2)
