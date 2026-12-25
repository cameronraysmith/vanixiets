"""Tests of prose_gate.py, each on commits of a scratch repository."""

import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parent
CONFIG = os.environ["PROSE_GATE_CONFIG"]
FINDING = re.compile(r"^(.+?):(\d+): (\w+): ", re.M)
FAILS = {
    "Assistant": "I hope this helps.",
    "Ceremony": "Note that the host restarts.",
    "Headers": "## Understanding the mesh",
    "Hedging": "The key is arguably safe.",
    "Metaphor": "The guard is load-bearing.",
    "NegativeParallelism": "The queue is not just slow, it is blocked.",
    "Overused": "It is a robust parser.",
    "PlainWords": "It stops in order to restart.",
    "SelfPraise": "The variable is named for clarity.",
    "Transitions": "Moreover, the host restarts.",
    "Tricolon": "It runs quickly, quietly, and safely.",
    "VagueReasons": "It is off for various reasons.",
    "Vocabulary": "We delve into the log.",
}
PASSES = [
    "In other words, it leaves a note that the backup ran effectively, as expected.",
    "## Best practices",
    "Consider whether the disk is full; in theory it cannot be.",
    "The provenance of a file, and the sentinel row that stands in for a host.",
    "The path is not absolute. It is relative.",
    "An underscore, the utilization, a holistic review, elevated rights and the leverage it gives.",
    "The daemon stops gracefully and follows best practices.",
    "The word `robust` is quoted.",
    "A flag, e.g. the first, i.e. the one that decides.",
    "The host's key, the commit's, and the daemon's.",
    "The file modules/nixos/ghq.nix, copied by setup-etc.pl to /etc/nix and read if necessary.",
    "Expand the prior to cover it; verify the utilization.",
]
OLD = "It is a robust parser.\n\nThe host restarts.\n"


class Gate(unittest.TestCase):
    def setUp(self):
        self.root = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)
        self.env = {
            **os.environ, "HOME": str(self.root), "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t",
        }
        self.git("init", "-q")
        self.git("commit", "-q", "--allow-empty", "-m", "base")

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, env=self.env, check=True, capture_output=True)

    def commit(self, **files):
        for name, text in files.items():
            (self.root / name).write_text(text)
        self.git("add", "-A")
        self.git("commit", "-q", "--allow-empty", "-m", "change")

    def gate(self, *args):
        return subprocess.run(
            [sys.executable, HERE / "prose_gate.py", *(args or ("--base", "HEAD^", "--head", "HEAD"))],
            cwd=self.root, env=self.env, capture_output=True, text=True,
        )

    def assert_findings(self, result, expected):
        found = {(path, int(line), rule) for path, line, rule in FINDING.findall(result.stdout)}
        self.assertEqual(found, set(expected), result.stdout + result.stderr)
        self.assertEqual(result.returncode, 1 if expected else 0, result.stderr)

    def assert_incomplete(self, result, reason):
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn(reason, result.stderr)

    def test_every_rule_fails_its_line(self):
        switched_on = set(re.findall(r"^\w+\.(\w+) = error$", pathlib.Path(CONFIG).read_text(), re.M))
        self.assertEqual(set(FAILS), switched_on)
        self.commit(**{"a.md": "\n\n".join(FAILS.values()) + "\n", "b.mdx": FAILS["Overused"] + "\n"})
        expected = {("a.md", 2 * i + 1, rule) for i, rule in enumerate(FAILS)}
        self.assert_findings(self.gate(), expected | {("b.mdx", 1, "Overused")})

    def test_phrases_left_to_authors_pass(self):
        self.commit(**{"a.md": "\n\n".join(PASSES) + "\n"})
        self.assert_findings(self.gate(), [])

    def test_untouched_line_passes(self):
        self.commit(**{"a.md": OLD})
        self.commit(**{"a.md": OLD.replace("restarts", "stops")})
        self.assert_findings(self.gate(), [])

    def test_edited_line_fails(self):
        self.commit(**{"a.md": OLD})
        self.commit(**{"a.md": OLD.replace("parser", "lexer")})
        self.assert_findings(self.gate(), [("a.md", 1, "Overused")])

    def test_moved_file_passes(self):
        self.commit(**{"a.md": OLD})
        self.git("mv", "a.md", "b.md")
        self.commit()
        self.assert_findings(self.gate(), [])

    def test_wrapped_phrase_fails_on_either_line(self):
        self.commit(**{"a.md": "It is off for\nvarious reasons.\n"})
        self.commit(**{"a.md": "It is off for\nvarious reasons today.\n"})
        self.assert_findings(self.gate(), [("a.md", 2, "VagueReasons")])

    def test_folded_frontmatter_names_the_line(self):
        self.commit(**{"a.md": "---\ndescription: >\n  A parser\n  of files.\n---\n"})
        self.commit(**{"a.md": "---\ndescription: >\n  A parser\n  of robust files.\n---\n"})
        self.assert_findings(self.gate(), [("a.md", 4, "Overused")])

    def test_code_block_passes(self):
        self.commit(**{"a.md": "```gherkin\nGiven a robust parser\n```\n"})
        self.assert_findings(self.gate(), [])

    def test_comments_are_read_and_code_is_not(self):
        self.commit(**{
            "a.nix": '# A robust set.\n{\n  robust = "robust"; # load-bearing\n  s = \'\'\n    # for clarity\n  \'\';\n}\n',
            "b.py": '"""A docstring that is off\nfor various reasons."""\n# ---\n# A robust call.\nrobust = "robust"\n',
        })
        self.assert_findings(self.gate(), [
            ("a.nix", 1, "Overused"), ("a.nix", 3, "Metaphor"), ("a.nix", 5, "SelfPraise"),
            ("b.py", 2, "VagueReasons"), ("b.py", 4, "Overused"),
        ])

    def test_untouched_comment_passes(self):
        self.commit(**{"a.nix": "# A robust set.\n{ a = 1; }\n"})
        self.commit(**{"a.nix": "# A robust set.\n{ a = 2; }\n"})
        self.assert_findings(self.gate(), [])

    def test_switching_vale_off_is_refused_and_has_no_effect(self):
        switches = ["<!-- vale off -->", "[comment]: # (vale off)", "<!-- vale Prose.Overused = NO -->", "<!-- vale style = Slop -->"]
        for switch in switches:
            with self.subTest(switch):
                self.commit(**{"a.md": f"{switch}\n\nIt is a robust parser.\n"})
                self.assert_findings(self.gate(), [("a.md", 1, "SwitchedOff"), ("a.md", 3, "Overused")])
                self.commit(**{"a.md": "\n"})
        self.commit(**{"a.md": "Never write `<!-- vale off -->`, with vale on the path.\n"})
        self.assert_findings(self.gate(), [])

    def test_exception_allows_one_phrase_in_one_file(self):
        self.commit(**{
            ".prose-exceptions": "# comment\n\na.md | Overused | Robust | The name of a revset.\n",
            "a.md": "The robust revset is crucial.\n", "b.md": "The robust revset.\n",
        })
        self.assert_findings(self.gate(), [("a.md", 1, "Overused"), ("b.md", 1, "Overused")])
        self.assertNotIn("'robust'", self.gate("--file", "a.md", "--base", "HEAD^").stdout)

    def test_bad_exception_stops(self):
        for line, reason in [
            ("a.md | Overuse | robust | A name.", "no rule Overuse"),
            ("a.md | Overused | robust", "expected `PATH | RULE | PHRASE | REASON`"),
            ("a.md | Overused | robust | ", "expected `PATH | RULE | PHRASE | REASON`"),
        ]:
            with self.subTest(line):
                self.commit(**{".prose-exceptions": line + "\n", "a.md": f"{line}\n"})
                self.assert_incomplete(self.gate(), reason)

    def test_misspelled_rule_in_the_configuration_stops(self):
        config = self.root / "vale.ini"
        config.write_text(pathlib.Path(CONFIG).read_text().replace("Prose.Overused", "Prose.Overusde"))
        self.env["PROSE_GATE_CONFIG"] = str(config)
        self.commit(**{"a.md": "It restarts.\n"})
        self.assert_incomplete(self.gate(), "no rule Prose.Overusde")

    def switch_on(self, *rules):
        """A configuration beside the shipped one with the one line of each rule changed."""
        text = pathlib.Path(CONFIG).read_text()
        for rule in rules:
            self.assertEqual(text.split("\n[**/openspec/")[0].count(f"\n{rule} = NO"), 1)
            text = text.replace(f"\n{rule} = NO", f"\n{rule} = error", 1)
        config = self.root / "vale.ini"
        config.write_text(text)
        self.env["PROSE_GATE_CONFIG"] = str(config)

    def test_every_rule_is_listed_and_switched_on_by_one_line(self):
        styles = pathlib.Path(CONFIG).parent / "styles"
        rules = {f"{p.parent.name}.{p.stem}" for style in ("Prose", "STE") for p in (styles / style).glob("*.yml")}
        listed = set(re.findall(r"^((?:Prose|STE)\.\w+) = (?:error|NO)$", pathlib.Path(CONFIG).read_text(), re.M))
        self.assertEqual(listed, rules)
        self.commit(**{"a.md": "The host may restart.\n"})
        self.assert_findings(self.gate(), [])
        self.switch_on("STE.Modals")
        self.assert_findings(self.gate(), [("a.md", 1, "Modals")])

    def test_shorthand_is_off_and_works_when_switched_on(self):
        self.commit(**{"a.md": "It reads logs, etc.\n\nStop and/or restart it.\n\nThe file setup-etc.pl writes /etc/nix, e.g. there.\n"})
        self.assert_findings(self.gate(), [])
        self.switch_on("Prose.Shorthand")
        self.assert_findings(self.gate(), [("a.md", 1, "Shorthand"), ("a.md", 3, "Shorthand")])

    def test_modals_never_touch_a_specification(self):
        self.switch_on("STE.Modals")
        (self.root / "openspec" / "specs" / "x").mkdir(parents=True)
        text = "The host SHALL restart, and it is a robust host.\n"
        self.commit(**{"openspec/specs/x/spec.md": text, "a.md": text})
        self.assert_findings(self.gate(), [
            ("a.md", 1, "Modals"), ("a.md", 1, "Overused"), ("openspec/specs/x/spec.md", 1, "Overused"),
        ])

    def test_hook_without_files_stops(self):
        self.assert_incomplete(self.gate("--hook"), "names no file")

    def test_unreadable_frontmatter_stops_and_names_the_file(self):
        self.commit(**{"a.md": "---\nx: [\n---\n"})
        self.assert_incomplete(self.gate(), "a.md")

    def test_generated_and_vendored_files_are_named_and_left_out(self):
        self.commit(**{
            ".gitattributes": "a.md linguist-vendored=true\nb.py linguist-generated\n",
            "a.md": FAILS["Overused"] + "\n", "b.py": "# A robust call.\n", "c.md": FAILS["Overused"] + "\n",
        })
        result = self.gate()
        self.assert_findings(result, [("c.md", 1, "Overused")])
        self.assertIn("not judged: a.md (generated or vendored), b.py (generated or vendored)", result.stderr)

    def test_misspelled_rule_that_is_off_stops(self):
        config = self.root / "vale.ini"
        config.write_text(pathlib.Path(CONFIG).read_text().replace("STE.Gerunds", "STE.Gerund"))
        self.env["PROSE_GATE_CONFIG"] = str(config)
        self.commit(**{"a.md": "It restarts.\n"})
        self.assert_incomplete(self.gate(), "no rule STE.Gerund")

    def test_hook_judges_the_named_staged_files(self):
        for name in ("a.md", "b.md"):
            (self.root / name).write_text(OLD)
        self.git("add", "-A")
        self.assert_findings(self.gate("--hook", "a.md"), [("a.md", 1, "Overused")])


if __name__ == "__main__":
    unittest.main()
