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
FINDING = re.compile(r"^(.+?):(\d+): ([\w.-]+): ", re.M)
RULE = re.compile(r"^([\w-]+\.\w+) = (?:error|warning|NO)$", re.M)
# For each rule of Slop, STE and Prose, and for one of each other set, a text it
# fails. Other rules may fail it too.
FAILS = {
    "Slop.Anthropomorphism": "The parser wants a newline.",
    "Slop.Assistant": "I hope this helps.",
    "Slop.Ceremony": "Note that the host restarts.",
    "Slop.EmDash": "The host — the first — restarts — twice.",
    "Slop.EmptyQualifiers": "It calls the appropriate handler.",
    "Slop.FillerConstruction": "Go ahead and restart it.",
    "Slop.Headers": "## Understanding the mesh",
    "Slop.Hedging": "The key is arguably safe.",
    "Slop.Metaphor": "The guard is load-bearing.",
    "Slop.NegativeParallelism": "The queue is not just slow, it is blocked.",
    "Slop.Overused": "It is a robust parser.",
    "Slop.ProcessNarration": "Let me check the disk.",
    "Slop.RestatesCode": "This function returns the host.",
    "Slop.SelfHedging": "I should mention the disk.",
    "Slop.SelfPraise": "The variable is named for clarity.",
    "Slop.SelfReference": "I can see the disk.",
    "Slop.Transitions": "Moreover, the host restarts.",
    "Slop.Tricolon": "It runs quickly, quietly, and safely.",
    "Slop.VagueReasons": "It is off for various reasons.",
    "Slop.Vocabulary": "We delve into the log.",
    "Prose.Ceremony": "Note that the disk is full.",
    "Prose.ChangesNothing": "It changes nothing about the disk.",
    "Prose.Headers": "## Understanding the disk",
    "Prose.Hedging": "The disk is arguably full.",
    "Prose.Metaphor": "The disk is load-bearing.",
    "Prose.NegativeParallelism": "The disk is not just slow, it is full.",
    "Prose.Overused": "It is a robust disk.",
    "Prose.PlainWords": "It stops in order to restart.",
    "Prose.SelfPraise": "The disk is named for clarity.",
    "Prose.Shorthand": "Stop and/or restart it.",
    "Prose.VagueReasons": "The disk is off for various reasons.",
    "STE.Ambiguity": "It reads logs, etc.",
    "STE.Articles": "Remove bolt.",
    "STE.Contractions": "The host doesn't restart.",
    "STE.Dictionary": "It will attempt a restart.",
    "STE.Gerunds": "The host is restarting.",
    "STE.Modals": "The host may restart.",
    "STE.NounClusters": "The disk backup file name is long.",
    "STE.OneInstruction": "- Stop the host and then start it.",
    "STE.ParagraphLength": "It stops. " * 7,
    "STE.PassiveVoice": "The host was stopped by the timer.",
    "STE.ProcedureLength": "- " + "word " * 21,
    "ai-tells.EmDashUsage": "It stops \u2014 at once.",
    "STE.SentenceLength": "The host " + "word " * 25 + "stops.",
}
# The rules that are on in every other test, whatever the project has chosen.
ON = [
    "Slop.Assistant", "Slop.Transitions", "Slop.Tricolon", "Slop.Vocabulary",
    "Prose.Ceremony", "Prose.Headers", "Prose.Hedging", "Prose.Metaphor", "Prose.NegativeParallelism",
    "Prose.Overused", "Prose.PlainWords", "Prose.SelfPraise", "Prose.VagueReasons",
]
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
        self.configure(ON)
        self.git("init", "-q")
        self.git("commit", "-q", "--allow-empty", "-m", "base")

    def configure(self, on, more="", shown=()):
        """The project's list with the rules of `on` as errors, those of `shown` as warnings and all others off."""
        text = RULE.sub(lambda m: f"{m[1]} = {'error' if m[1] in on else 'warning' if m[1] in shown else 'NO'}", pathlib.Path(CONFIG).read_text())
        directory = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, directory, ignore_errors=True)
        self.config = directory / "vale.ini"
        self.config.write_text(text + more)
        self.env["PROSE_GATE_CONFIG"] = str(self.config)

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

    def test_every_rule_stands_in_the_list_once_and_fails_its_text(self):
        styles = pathlib.Path(CONFIG).parent / "styles"
        shipped = {f"{p.parent.name}.{p.stem}" for p in styles.glob("*/*.yml")}
        self.assertEqual(sorted(RULE.findall(pathlib.Path(CONFIG).read_text())), sorted(shipped))
        self.assertEqual({r for r in shipped if r.split(".")[0] in ("Slop", "STE", "Prose")}, set(FAILS) - {"ai-tells.EmDashUsage"})
        self.configure(shipped)
        self.commit(**{"a.md": "\n\n".join(FAILS.values()) + "\n"})
        found = {(int(line), rule) for _, line, rule in FINDING.findall(self.gate().stdout)}
        self.assertEqual({(2 * i + 1, rule) for i, rule in enumerate(FAILS)} - found, set())

    def test_blast_radius_is_refused(self):
        self.commit(**{"a.md": "It limits the blast radius.\n"})
        self.assert_findings(self.gate(), [("a.md", 1, "Prose.Metaphor")])

    def test_the_programs_get_no_variable_of_the_caller(self):
        shims = self.root / "shims"
        shims.mkdir()
        for program in ("vale", "uncomment"):
            shim = shims / program
            shim.write_text(f"#!/bin/sh\nenv > {shims}/{program}.env\nexec {shutil.which(program)} \"$@\"\n")
            shim.chmod(0o755)
        self.commit(**{"a.nix": "# A robust set.\n{ }\n"})
        self.env |= {"PATH": f"{shims}:{self.env['PATH']}", "PLANTED_TOKEN": "x"}
        self.assert_findings(self.gate(), [("a.nix", 1, "Prose.Overused")])
        for program in ("vale", "uncomment"):
            seen = (shims / f"{program}.env").read_text()
            self.assertIn("HOME=", seen)
            self.assertNotIn("PLANTED_TOKEN", seen)

    def test_mdx_is_read(self):
        self.commit(**{"b.mdx": OLD})
        self.assert_findings(self.gate(), [("b.mdx", 1, "Prose.Overused")])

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
        self.assert_findings(self.gate(), [("a.md", 1, "Prose.Overused")])

    def test_moved_file_is_judged(self):
        self.commit(**{"a.md": OLD})
        self.git("mv", "a.md", "b.md")
        self.commit()
        self.assert_findings(self.gate(), [("b.md", 1, "Prose.Overused")])

    def test_a_file_moved_to_a_path_switched_off_is_named(self):
        self.commit(**{".gitattributes": "old/** -prose-gate\n", "a.md": OLD})
        (self.root / "old").mkdir()
        self.git("mv", "a.md", "old/a.md")
        self.commit()
        result = self.gate()
        self.assert_findings(result, [])
        self.assertIn("not judged: old/a.md (switched off for its path)", result.stderr)

    def test_a_sentence_counts_when_a_neighbouring_line_of_it_changes(self):
        text = "It is a robust\nparser of files.\nIt stops.\n\nIt ends.\n"
        self.commit(**{"a.md": text})
        self.commit(**{"a.md": text.replace("of files", "of all files")})
        self.assert_findings(self.gate(), [("a.md", 2, "Prose.Overused")])
        self.commit(**{"a.md": text})
        self.commit(**{"a.md": text.replace("It stops", "It starts")})
        self.assert_findings(self.gate(), [])

    def test_a_paragraph_counts_when_a_sentence_is_added(self):
        self.configure(["STE.ParagraphLength"])
        text = "It stops.\n" * 6
        self.commit(**{"a.md": text})
        self.commit(**{"a.md": text + "It ends.\n"})
        self.assert_findings(self.gate(), [("a.md", 7, "STE.ParagraphLength")])

    def test_a_row_and_an_item_count_by_themselves(self):
        self.configure(["STE.SentenceLength", "STE.ProcedureLength"])
        long = "word " * 30
        for name, head, row in [("table.md", "| a | b |\n|---|---|\n", "| x | {} |\n"), ("list.md", "", "- {}\n")]:
            with self.subTest(name):
                rule = "STE.SentenceLength" if head else "STE.ProcedureLength"
                old = head + row.format(long) + row.format("It stops.")
                self.commit(**{name: old})
                short = row.format("It runs.")
                self.commit(**{name: head + short + old[len(head):] + short})
                self.assert_findings(self.gate(), [])
                self.commit(**{name: old})
                self.commit(**{name: old + row.format(long)})
                found = FINDING.findall(self.gate().stdout)
                self.assertEqual({int(line) for _, line, _ in found}, {old.count("\n") + 1})
                self.assertIn(rule, {r for *_, r in found})

    def test_more_texts_than_one_command_can_name(self):
        name = "long" * 60 + ".py"
        lines = 10_000
        text = "".join(f"x{i} = {i}\n# It stops.\n" for i in range(lines))
        self.commit(**{name: "# It is a robust disk.\n" + text + "x = 0\n# It is a robust disk.\n"})
        self.assert_findings(self.gate(), [(name, 1, "Prose.Overused"), (name, 2 * lines + 3, "Prose.Overused")])

    def test_only_what_a_merge_adds_itself_is_judged(self):
        self.commit(**{"a.md": "It stops.\n"})
        self.git("checkout", "-q", "-b", "side", "HEAD^")
        self.commit(**{"b.md": OLD})
        self.git("checkout", "-q", "-")
        self.git("merge", "-q", "--no-edit", "side")
        self.assert_findings(self.gate("--commit", "HEAD"), [])
        (self.root / "a.md").write_text("It is a robust disk.\n")
        self.git("commit", "-q", "-a", "--amend", "--no-edit")
        self.assert_findings(self.gate("--commit", "HEAD"), [("a.md", 1, "Prose.Overused")])

    def test_a_change_does_not_bring_its_own_marks(self):
        self.commit(**{"c.md": "It stops.\n"})
        self.commit(**{
            "a.md": OLD, "b.md": OLD, ".gitattributes": "a.md -prose-gate\n",
            ".prose-exceptions": "b.md | Prose.Overused | robust | A name.\n",
        })
        self.assert_findings(self.gate("--commit", "HEAD"), [])
        self.assert_findings(self.gate("--commit", "HEAD", "--marks", "HEAD^"), [("a.md", 1, "Prose.Overused"), ("b.md", 1, "Prose.Overused")])

    def test_the_tree_is_reported_with_the_commit_of_each_line(self):
        self.commit(**{"a.md": OLD})
        (self.root / "a.md").write_text(OLD + "\nIt is a robust disk.\n")
        self.git("commit", "-q", "-a", "-m", "second")
        result = self.gate("--tree", "HEAD")
        self.assert_findings(result, [("a.md", 1, "Prose.Overused"), ("a.md", 5, "Prose.Overused")])
        self.assertRegex(result.stdout, r"a.md:1: .*\[[0-9a-f]+ change\]\n(?s:.*)a.md:5: .*\[[0-9a-f]+ second\]\n")

    def test_wrapped_phrase_fails_on_either_line(self):
        self.commit(**{"a.md": "It is off for\nvarious reasons.\n"})
        self.commit(**{"a.md": "It is off for\nvarious reasons today.\n"})
        self.assert_findings(self.gate(), [("a.md", 2, "Prose.VagueReasons")])

    def test_folded_frontmatter_names_the_line(self):
        self.commit(**{"a.md": "---\nsummary: >\n  The parser ends.\n  It reads files.\n---\n"})
        self.commit(**{"a.md": "---\nsummary: >\n  The parser ends.\n  It reads robust files.\n---\n"})
        self.assert_findings(self.gate(), [("a.md", 4, "Prose.Overused")])

    def test_the_description_of_a_skill_is_not_read(self):
        self.commit(**{"a.md": "---\nname: x\ndescription: >\n  A robust\n  parser.\ntitle: A robust title\n---\n\nA robust text.\n"})
        self.assert_findings(self.gate(), [("a.md", 6, "Prose.Overused"), ("a.md", 9, "Prose.Overused")])

    def test_a_dash_in_a_range_or_a_heading_passes(self):
        self.configure(["ai-tells.EmDashUsage"])
        self.commit(**{"a.md": "## A185 \u2014 a name\n\nPages 3\u20135.\n\n- [ ] Do it \u2014 verify: it runs.\n"})
        self.assert_findings(self.gate(), [])

    def test_code_block_passes(self):
        self.commit(**{"a.md": "```gherkin\nGiven a robust parser\n```\n"})
        self.assert_findings(self.gate(), [])

    def test_comments_are_read_and_code_is_not(self):
        self.commit(**{
            "a.nix": '# A robust set.\n{\n  robust = "robust"; # load-bearing\n  s = \'\'\n    # for clarity\n  \'\';\n}\n',
            "b.py": '"""A docstring that is off\nfor various reasons."""\n# ---\n# A robust call.\nrobust = "robust"\n',
        })
        self.assert_findings(self.gate(), [
            ("a.nix", 1, "Prose.Overused"), ("a.nix", 3, "Prose.Metaphor"), ("a.nix", 5, "Prose.SelfPraise"),
            ("b.py", 2, "Prose.VagueReasons"), ("b.py", 4, "Prose.Overused"),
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
                self.assert_findings(self.gate(), [("a.md", 1, "SwitchedOff"), ("a.md", 3, "Prose.Overused")])
                self.commit(**{"a.md": "\n"})
        self.commit(**{"a.md": "Never write `<!-- vale off -->`, with vale on the path.\n"})
        self.assert_findings(self.gate(), [])

    def test_exception_allows_one_phrase_in_one_file(self):
        self.commit(**{
            ".prose-exceptions": "# comment\n\na.md | Prose.Overused | Robust | The name of a revset.\n",
            "a.md": "The robust revset is crucial.\n", "b.md": "The robust revset.\n",
        })
        self.assert_findings(self.gate(), [("a.md", 1, "Prose.Overused"), ("b.md", 1, "Prose.Overused")])
        self.assertNotIn("'robust'", self.gate("--file", "a.md", "--base", "HEAD^").stdout)

    def test_bad_exception_stops(self):
        for line, reason in [
            ("a.md | Prose.Overuse | robust | A name.", "no rule Prose.Overuse"),
            ("a.md | Prose.Overused | robust", "expected `PATH | RULE | PHRASE | REASON`"),
            ("a.md | Prose.Overused | robust | ", "expected `PATH | RULE | PHRASE | REASON`"),
        ]:
            with self.subTest(line):
                self.commit(**{".prose-exceptions": line + "\n", "a.md": f"{line}\n"})
                self.assert_incomplete(self.gate(), reason)

    def test_paths_with_the_attribute_unset_are_named_and_left_out(self):
        (self.root / "old").mkdir()
        self.commit(**{".gitattributes": "old/** -prose-gate\n", "old/a.md": OLD, "b.md": OLD})
        result = self.gate()
        self.assert_findings(result, [("b.md", 1, "Prose.Overused")])
        self.assertIn("not judged: old/a.md (switched off for its path)", result.stderr)

    def test_misspelled_rule_stops(self):
        for rule in ("Prose.Overused", "STE.Gerunds"):
            with self.subTest(rule):
                self.configure(ON)
                self.config.write_text(self.config.read_text().replace(rule, rule + "x"))
                self.commit(**{"a.md": f"It restarts for {rule}.\n"})
                self.assert_incomplete(self.gate(), f"no rule {rule}x")

    def test_shorthand_spares_file_names(self):
        self.configure(["Prose.Shorthand"])
        self.commit(**{"a.md": "It reads logs, etc.\n\nThe file setup-etc.pl writes /etc/nix, e.g. there.\n"})
        self.assert_findings(self.gate(), [("a.md", 1, "Prose.Shorthand")])

    def test_a_project_sets_a_rule_otherwise(self):
        self.configure(["STE.SentenceLength", "Prose.Overused"])
        text = "The robust host " + "word " * 25 + "stops.\n"
        self.commit(**{"a.md": text})
        self.assert_findings(self.gate(), [("a.md", 1, "Prose.Overused"), ("a.md", 1, "STE.SentenceLength")])
        self.commit(**{"a.md": "\n"})
        self.commit(**{"a.md": text, ".prose-rules": "# comment\nSTE.SentenceLength | max 40 | Lowered later.\nProse.Overused | NO | A trial.\nSTE.Modals | error | A trial.\n"})
        self.assert_findings(self.gate(), [])
        self.assert_findings(self.gate("--commit", "HEAD", "--marks", "HEAD^"), [("a.md", 1, "Prose.Overused"), ("a.md", 1, "STE.SentenceLength")])
        self.commit(**{"b.md": "It may stop.\n"})
        self.assert_findings(self.gate(), [("b.md", 1, "STE.Modals")])

    def test_bad_setting_stops(self):
        for line, reason in [
            ("Prose.Overused | NO", "expected `RULE"), ("Prose.Overused | off | A trial.", "expected `RULE"),
            ("Prose.Overusde | NO | A trial.", "no rule Prose.Overusde"), ("Prose.Overused | max 3 | A trial.", "has no limit"),
        ]:
            with self.subTest(line):
                self.commit(**{".prose-rules": line + "\n", "a.md": f"{line}\n"})
                self.assert_incomplete(self.gate(), reason)

    def test_a_dash_in_a_table_passes(self):
        self.configure(["ai-tells.EmDashUsage"])
        self.commit(**{"a.md": "| a | b |\n|---|---|\n| x | \u2014 |\n\nIt stops \u2014 at once.\n"})
        self.assert_findings(self.gate(), [("a.md", 5, "ai-tells.EmDashUsage")])

    def test_an_indented_block_in_a_comment_is_not_read(self):
        self.commit(**{
            "a.nix": "# Run it so:\n#     robust --now\n# It is a robust set.\n{ }\n",
            "b.py": '"""A docstring.\n\n    It is a robust parser:\n\n        robust --now\n    """\n',
            "c.nix": "# - It is a set\n#     of robust things.\n{ }\n",
        })
        self.assert_findings(self.gate(), [("a.nix", 3, "Prose.Overused"), ("b.py", 3, "Prose.Overused"), ("c.nix", 2, "Prose.Overused")])

    def test_a_warning_is_shown_and_stops_nothing(self):
        self.configure(["Prose.Overused"], shown=["STE.PassiveVoice"])
        self.commit(**{"a.md": "The host was stopped by the timer.\n"})
        result = self.gate()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertRegex(result.stdout, r"^a.md:1: STE.PassiveVoice: .*\(was stopped\) \(only shown\)\n$")
        self.commit(**{"a.md": "The robust host was stopped by the timer.\n"})
        self.assert_findings(self.gate(), [("a.md", 1, "Prose.Overused"), ("a.md", 1, "STE.PassiveVoice")])

    def test_a_message_is_judged_when_the_commit_touches_the_project(self):
        self.configure(ON, "\n[**/COMMIT_EDITMSG.markdown]\nai-tells-commits.CommitSelfReference = error\n")
        self.env["PROSE_GATE_PROJECT_HAS"] = "crates/mine"
        (self.root / "mine/crates/mine").mkdir(parents=True)
        message = self.root / "message"
        message.write_text("feat: a robust parser\n\nThis commit adds one.\n\n# This commit adds a comment.\n")
        for name, expected in (("other.txt", []), ("mine/a.txt", [("COMMIT_EDITMSG", 3, "ai-tells-commits.CommitSelfReference")])):
            with self.subTest(name):
                (self.root / name).write_text("x\n")
                self.git("add", name)
                self.assert_findings(self.gate("--message", "message"), expected)
        self.git("commit", "-q", "-m", "This commit adds a line")
        self.assert_findings(self.gate("--message-of", "HEAD"), [("COMMIT_EDITMSG", 1, "ai-tells-commits.CommitSelfReference")])

    def test_a_possessive_is_no_contraction(self):
        self.configure(["STE.Contractions"])
        self.commit(**{"a.md": "It is Datastar's `file`, the host's, by Let's Encrypt.\nParse, don't validate.\n\nIt's here.\n\nThey don't stop.\n"})
        self.assert_findings(self.gate(), [("a.md", 4, "STE.Contractions"), ("a.md", 6, "STE.Contractions")])

    def test_a_slash_in_a_path_or_a_name_is_not_ambiguous(self):
        self.configure(["STE.Ambiguity"])
        self.commit(**{"a.md": "The reader/writer pair stops.\n\nSee apps/ironstar/docs, NixOS/nix, docs/notes.md and https://example.org/some/page.\n"})
        self.assert_findings(self.gate(), [("a.md", 1, "STE.Ambiguity")])

    def test_a_section_for_some_paths_holds(self):
        self.configure(["STE.Modals"], "\n[**/openspec/**/*.md]\nSTE.Modals = NO\n")
        (self.root / "openspec").mkdir()
        self.commit(**{"openspec/spec.md": "It might restart.\n", "a.md": "It might restart.\n"})
        self.assert_findings(self.gate(), [("a.md", 1, "STE.Modals")])

    def test_only_the_project_is_judged_and_by_its_own_exceptions(self):
        self.env["PROSE_GATE_PROJECT_HAS"] = "crates/mine"
        for directory in ("apps/mine/crates/mine", "apps/other"):
            (self.root / directory).mkdir(parents=True)
        (self.root / "apps/mine/crates/mine/x").touch()
        self.commit(**{
            "top.md": OLD, "apps/other/a.md": OLD, "apps/mine/a.md": OLD, "apps/mine/b.md": OLD,
            ".prose-exceptions": "apps/mine/b.md | Prose.Overused | robust | Not the project's file.\n",
            "apps/mine/.prose-exceptions": "a.md | Prose.Overused | robust | A name.\n",
        })
        result = self.gate()
        self.assert_findings(result, [("apps/mine/b.md", 1, "Prose.Overused")])
        self.assertIn("apps/other/a.md (outside the project)", result.stderr)
        self.assertIn("top.md (outside the project)", result.stderr)
        self.git("rm", "-rq", "--cached", ".")
        shutil.rmtree(self.root / "apps")
        self.assert_findings(self.gate(), [("apps/mine/b.md", 1, "Prose.Overused")])

    def test_hook_without_files_stops(self):
        self.assert_incomplete(self.gate("--hook"), "names no file")

    def test_unreadable_frontmatter_stops_and_names_the_file(self):
        self.commit(**{"a.md": "---\nx: [\n---\n"})
        self.assert_incomplete(self.gate(), "a.md")

    def test_generated_and_vendored_files_are_named_and_left_out(self):
        self.commit(**{
            ".gitattributes": "a.md linguist-vendored=true\nb.py linguist-generated\n",
            "a.md": FAILS["Prose.Overused"] + "\n", "b.py": "# A robust call.\n", "c.md": FAILS["Prose.Overused"] + "\n",
        })
        result = self.gate()
        self.assert_findings(result, [("c.md", 1, "Prose.Overused")])
        self.assertIn("not judged: a.md (generated or vendored), b.py (generated or vendored)", result.stderr)

    def test_hook_judges_the_named_staged_files(self):
        for name in ("a.md", "b.md"):
            (self.root / name).write_text(OLD)
        self.git("add", "-A")
        self.assert_findings(self.gate("--hook", "a.md"), [("a.md", 1, "Prose.Overused")])


if __name__ == "__main__":
    unittest.main()
