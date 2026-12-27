"""The arXiv route's reference list: latex_prepass.py, pandoc-prelude.tex and
check_latex_conversion.py on invented sources. DOC_TO_MD_SCRIPTS names the
skill's scripts directory; pandoc must be on PATH."""

import os
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = os.environ["DOC_TO_MD_SCRIPTS"]
FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")
PRELUDE = os.path.join(SCRIPTS, "pandoc-prelude.tex")
# Words no test's PDF text or bibliography holds.
FILLER = " ".join(f"zzfiller{a}{b}" for a in "abcde" for b in "abcdefgh")


def check_run(tmp, markdown, source=None, log=None, pdf=None, options=()):
    """Run the check with every argument it requires. Without a source, the
    markdown gets a title, authors and a section that pass, so that a test
    meets only the measures it is about."""
    def write(name, text):
        path = os.path.join(tmp, name)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        return path

    if source is None:
        with open(markdown, encoding="utf-8") as f:
            text = f.read()
        markdown = write("stand-in.md", f"---\ntitle: T\nauthor: A\n---\n\n{text}\n\n{FILLER}\n")
        source = write("stand-in.tex", f"\\section{{Filler}}\n{FILLER}\n")
    log = log or write("empty.log", "")
    pdf = pdf or write("empty.txt", "")
    argv = ["python3", os.path.join(SCRIPTS, "check_latex_conversion.py")]
    argv += ["--markdown", markdown, "--source", source, "--pandoc-log", log, "--pdf-text", pdf, *options]
    return subprocess.run(argv, capture_output=True, text=True)


class Source(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def fixture(self, name):
        path = os.path.join(tempfile.mkdtemp(dir=self.tmp), name)
        shutil.copytree(os.path.join(FIXTURES, name), path)
        for directory, _, files in os.walk(path):
            os.chmod(directory, 0o755)
            for file in files:
                os.chmod(os.path.join(directory, file), 0o644)
        return path

    def edit(self, path, old, new):
        with open(path, encoding="utf-8") as f:
            text = f.read()
        self.assertIn(old, text)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text.replace(old, new))

    def prepass(self, source, prelude=True):
        argv = ["python3", os.path.join(SCRIPTS, "latex_prepass.py")] + (["--prelude", PRELUDE] if prelude else [])
        run = subprocess.run(argv + ["main.tex"], cwd=source, capture_output=True, text=True)
        prepared = os.path.join(self.tmp, "prepared.tex")
        with open(prepared, "w", encoding="utf-8") as f:
            f.write(run.stdout)
        self.messages = run.stderr.strip().splitlines()
        return run.returncode, self.messages[-1], prepared

    def pandoc(self, source, prepared, *extra):
        markdown, log = os.path.join(self.tmp, "out.md"), os.path.join(self.tmp, "pandoc.log")
        with open(log, "w") as stderr:
            subprocess.run(
                ["pandoc", prepared, "--from", "latex", "--to", "markdown", "--wrap=none", "-o", markdown, *extra],
                cwd=source, stderr=stderr, check=True,
            )
        with open(markdown, encoding="utf-8") as f:
            return f.read(), markdown, log

    def check(self, markdown, log=None):
        """The exit status and the citations line of the check's output."""
        run = check_run(self.tmp, markdown, log=log)
        return run.returncode, run.stdout.splitlines()[0] + "\n"


class Bbl(Source):
    def test_a_bbl_becomes_a_keyed_list_and_every_citation_resolves(self):
        source = self.fixture("bbl")
        code, status, prepared = self.prepass(source)
        self.assertEqual((code, status), (0, "latex_prepass: bibliography=bbl citations=3 entries=3"))
        text, markdown, log = self.pandoc(source, prepared)
        self.assertIn("# References", text)
        for key in ("elowitz2000", "gardner2000", "quill2021a"):
            self.assertIn(f"\n{key}\n", text)
        self.assertEqual(self.check(markdown, log), (0, "citations cited=3 entries=3 unresolved=-\n"))

    def test_the_prelude_keeps_authors_and_titles_in_bibinfo_markup(self):
        source = self.fixture("bbl")
        _, _, prepared = self.prepass(source)
        with_prelude, _, _ = self.pandoc(source, prepared)
        _, _, prepared = self.prepass(source, prelude=False)
        without, _, _ = self.pandoc(source, prepared)
        self.assertIn("A.\u00a0Quill, Imaginary noise in invented circuits, J. Invented Biol. 7 (2021).", with_prelude)
        self.assertNotIn("Imaginary noise", without)

    def test_a_definition_in_the_source_wins_over_the_prelude(self):
        source = self.fixture("bbl")
        self.edit(os.path.join(source, "main.tex"), "\\begin{document}", "\\newcommand{\\urlprefix}{Online: }\n\\begin{document}")
        _, _, prepared = self.prepass(source)
        self.assertIn("latex_prepass: the source defines \\urlprefix itself; the prelude's definition is not used", self.messages)
        text, _, _ = self.pandoc(source, prepared)
        self.assertIn("Online: <https://example.invalid/imaginary-noise>", text)

    def test_the_elsarticle_doi_and_url_prefixes_print_once(self):
        source = self.fixture("bbl")
        self.edit(os.path.join(source, "main.bbl"), "(\\bibinfo{year}{2021}).", "(\\bibinfo{year}{2021}). \\DOIprefix\\doi{10.0000/invented}. \\URLprefix done.")
        _, _, prepared = self.prepass(source)
        text, _, _ = self.pandoc(source, prepared)
        self.assertIn("(2021). doi:10.0000/invented. URL: done.", " ".join(text.split()))

    def test_the_bbl_wins_over_a_bib(self):
        source = self.fixture("bbl")
        _, status, _ = self.prepass(source)
        self.assertTrue(status.startswith("latex_prepass: bibliography=bbl"), status)

    def test_a_citation_without_an_entry_is_named(self):
        source = self.fixture("bbl")
        self.edit(os.path.join(source, "sections", "intro.tex"), r"\citet{gardner2000}", r"\citet{gardner2000,absent2020}")
        _, _, prepared = self.prepass(source)
        _, markdown, log = self.pandoc(source, prepared)
        self.assertEqual(self.check(markdown, log), (1, "citations cited=4 entries=3 unresolved=absent2020\n"))

    def test_without_the_prepass_nothing_resolves(self):
        source = self.fixture("bbl")
        _, markdown, log = self.pandoc(source, os.path.join(source, "main.tex"))
        code, out = self.check(markdown, log)
        self.assertEqual(code, 1)
        self.assertIn("entries=0 unresolved=elowitz2000,gardner2000,quill2021a", out)

    def test_a_thebibliography_written_in_the_source_is_keyed(self):
        source = self.fixture("inline")
        code, status, prepared = self.prepass(source)
        self.assertEqual((code, status), (0, "latex_prepass: bibliography=bbl citations=1 entries=1"))
        _, markdown, log = self.pandoc(source, prepared)
        self.assertEqual(self.check(markdown, log)[0], 0)


class Bib(Source):
    def test_a_bib_alone_is_named_for_citeproc_and_resolves(self):
        source = self.fixture("bib")
        code, status, prepared = self.prepass(source)
        self.assertEqual((code, status), (0, "latex_prepass: bibliography=bib citations=2 bib=refs.bib"))
        text, markdown, log = self.pandoc(source, prepared, "--citeproc")
        self.assertIn("ref-gardner2000", text)
        self.assertEqual(self.check(markdown, log), (0, "citations cited=0 entries=2 unresolved=-\n"))
        run = check_run(self.tmp, markdown, source=prepared, log=log)
        self.assertEqual(run.stdout.splitlines()[0], "citations cited=2 entries=2 unresolved=-")

    def test_a_key_citeproc_cannot_find_is_named(self):
        source = self.fixture("bib")
        self.edit(os.path.join(source, "main.tex"), r"\citep{elowitz2000}", r"\citep{elowitz2000,absent2020}")
        _, _, prepared = self.prepass(source)
        _, markdown, log = self.pandoc(source, prepared, "--citeproc")
        code, out = self.check(markdown, log)
        self.assertEqual(code, 1)
        self.assertIn("unresolved=absent2020", out)


class NoBibliography(Source):
    def test_citations_without_a_bibliography_exit_2(self):
        source = self.fixture("none")
        code, status, _ = self.prepass(source)
        self.assertEqual((code, status), (2, "latex_prepass: bibliography=none citations=1"))

    def test_a_commented_citation_is_not_counted(self):
        source = self.fixture("bbl")
        _, status, _ = self.prepass(source)
        self.assertIn("citations=3", status)

    def test_biblatex_citations_without_a_bibliography_exit_2(self):
        source = self.fixture("biblatex")
        code, status, _ = self.prepass(source)
        self.assertEqual((code, status), (2, "latex_prepass: bibliography=none citations=3"))


class Robustness(Source):
    def test_a_percent_encoded_url_in_a_bbl_survives(self):
        source = self.fixture("encoded")
        code, status, prepared = self.prepass(source)
        self.assertEqual((code, status), (0, "latex_prepass: bibliography=bbl citations=1 entries=1"))
        text, markdown, log = self.pandoc(source, prepared)
        self.assertIn("<https://example.invalid/papers%2Fimaginary%20noise.pdf> (archived).", text)
        self.assertNotIn("a real comment", text)
        self.assertEqual(self.check(markdown, log)[0], 0)

    def test_a_group_never_closed_exits_3_and_shows_where(self):
        source = self.fixture("unbalanced")
        code, status, _ = self.prepass(source)
        self.assertEqual(code, 3)
        self.assertTrue(status.startswith("latex_prepass: a { is never closed by } in: '{gardner2000\\nT.~S. Gardner"), status)

    def test_the_only_bbl_is_used_when_none_is_named_after_the_main_file(self):
        source = self.fixture("otherbbl")
        code, status, _ = self.prepass(source)
        self.assertEqual((code, status), (0, "latex_prepass: bibliography=bbl citations=1 entries=1"))
        self.assertIn("latex_prepass: no main.bbl; using paper.bbl, the only .bbl in the source", self.messages)

    def test_two_other_bbl_files_are_not_chosen_between(self):
        source = self.fixture("otherbbl")
        os.makedirs(os.path.join(source, "old"))
        shutil.copy(os.path.join(source, "paper.bbl"), os.path.join(source, "old", "draft.bbl"))
        code, status, _ = self.prepass(source)
        self.assertEqual((code, status), (2, "latex_prepass: bibliography=none citations=1"))
        self.assertIn("latex_prepass: no main.bbl, and 2 other .bbl files (old/draft.bbl, paper.bbl); using none", self.messages)


if __name__ == "__main__":
    unittest.main(verbosity=2)
