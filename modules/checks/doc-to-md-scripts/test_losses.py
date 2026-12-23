"""What pandoc drops from an arXiv source without a word, and the repairs of
latex_prepass.py and pandoc-prelude.tex, on an invented elsarticle source."""

import os
import re
import subprocess
import unittest

from test_bibliography import SCRIPTS, Source, check_run

PDF_TEXT = "\f".join([
    "arXiv:2401.01234v2 [q-bio.MN] 3 Jan 2024\n"
    "Invented kinetics of a synthetic toggle*\nAda Quill\n"
    "Institute of Imaginary Biology, Nowhere\nEmail: quill@example.invalid\n"
    "Funded by the Invented Foundation for Imaginary Research.\nCorresponding author.\n"
    "Abstract\nWe study an invented toggle switch with bistable kinetics.\n"
    "Preprint submitted to Invented Journal\n1\n",
    "1. Strengths and limitations\n"
    "Table 1: Strengths and limitations of the invented approach.\n"
    "Aspect Note\nSpeed fast\n"
    "+ Handles stochastic switching between invented states.\n"
    "\u2212 Ignores cell division entirely.\n"
    "\u2022 An ordinary item keeps its bullet.\n"
    "Toggle A switch with two stable states.\n"
    "* A nested label inside a description.\n"
    "Preprint submitted to Invented Journal\n2\n",
    "Preprint submitted to Invented Journal\n3\n",
])


class Losses(Source):
    def convert(self, repaired=True):
        source = self.fixture("losses")
        if repaired:
            code, status, prepared = self.prepass(source)
            self.assertEqual((code, status), (0, "latex_prepass: bibliography=none citations=0"))
        else:
            prepared = os.path.join(source, "main.tex")
        return self.pandoc(source, prepared, "--standalone", "--verbose")

    def coverage(self, markdown, log):
        pdf = os.path.join(self.tmp, "pdf.txt")
        with open(pdf, "w", encoding="utf-8") as f:
            f.write(PDF_TEXT)
        run = check_run(self.tmp, markdown, log=log, pdf=pdf)
        return run.returncode, run.stdout.splitlines()

    def test_the_repairs_are_counted(self):
        source = self.fixture("losses")
        self.prepass(source)
        self.assertIn("latex_prepass: repaired item-labels=3 wide-tables=1", self.messages)

    def test_custom_item_labels_stay_and_description_terms_are_untouched(self):
        text, _, _ = self.convert()
        self.assertIn("- **+** Handles stochastic switching", text)
        self.assertIn("- **$-$** Ignores cell division", text)
        self.assertIn("- An ordinary item keeps its bullet.", text)
        self.assertIn("Toggle\n\n: A switch with two stable states.", text)
        self.assertIn("- **\\*** A nested label inside a description.", text)

    def test_a_wide_table_keeps_its_caption(self):
        text, _, _ = self.convert()
        self.assertIn(": Strengths and limitations of the invented approach.", text)
        unrepaired, _, _ = self.convert(repaired=False)
        self.assertNotIn("of the invented approach", unrepaired)

    def test_the_front_matter_is_kept(self):
        text, _, _ = self.convert()
        for kept in (
            "Note: Funded by the Invented Foundation for Imaginary Research.",
            "Corresponding author: Corresponding author.",
            "Email: quill@example.invalid",
            "Affiliation: organization=Institute of Imaginary Biology,city=Nowhere",
        ):
            self.assertIn(kept, text)

    def test_the_repaired_conversion_covers_the_pdf_text(self):
        _, markdown, log = self.convert()
        code, lines = self.coverage(markdown, log)
        self.assertEqual(code, 0, lines)
        self.assertEqual(lines[1:3], ["coverage distinct=0.979 recall=0.984 pdf-words=62 floor=0.85", "missing words=1: table(1)"])

    def test_the_unrepaired_conversion_falls_below_the_floor(self):
        _, markdown, log = self.convert(repaired=False)
        code, lines = self.coverage(markdown, log)
        self.assertEqual(code, 1)
        self.assertTrue(lines[1].startswith("coverage distinct=0."), lines[1])
        self.assertIn("imaginary(2)", lines[2])
        self.assertIn("skipped commands=", lines[-1])
        self.assertIn("\\ead(1)", lines[-1])


class MeasuredSource(Source):
    def convert_fixture(self, name, *edits):
        source = self.fixture(name)
        for old, new in edits:
            self.edit(os.path.join(source, "main.tex"), old, new)
        _, _, prepared = self.prepass(source)
        text, markdown, log = self.pandoc(source, prepared, "--standalone", "--verbose")
        return text, prepared, markdown, log

    def measure(self, prepared, markdown, log):
        """The check's exit status and its lines by the measure that starts them."""
        run = check_run(self.tmp, markdown, source=prepared, log=log)
        lines = run.stdout.splitlines()

        def line(start):
            return next((text for text in lines if text.startswith(start)), "")

        return run.returncode, line


def appended(latex):
    return ("\\end{document}", latex + "\\end{document}")


class Captions(MeasuredSource):
    def convert(self, *edits):
        _, prepared, markdown, log = self.convert_fixture("captions", *edits)
        return self.measure(prepared, markdown, log)

    def test_every_typeset_caption_kept_passes_and_a_dropped_citation_is_named(self):
        code, line = self.convert()
        self.assertEqual(code, 0)
        self.assertEqual(line("captions"), "captions source=5 markdown=5 lost=0:")
        self.assertEqual(line("dropped citations"), "dropped citations=1: quill2021(1)")

    def test_a_caption_pandoc_drops_fails_and_is_named(self):
        code, line = self.convert(appended("\\begin{center}\\captionof{figure}{A caption that is lost.}\\end{center}\n"))
        self.assertEqual(code, 1)
        self.assertEqual(line("captions"), 'captions source=6 markdown=5 lost=1: "A caption that is lost."')


class Sections(MeasuredSource):
    NOT_JUDGED = '"Identities" (0 words of prose) 5 "Thanks" (3 words of prose)'

    def convert(self, *edits, removed=()):
        """The check on the conversion without the lines that start with one of
        the given words."""
        text, prepared, markdown, log = self.convert_fixture("sections", *edits)
        for start in removed:
            whole = next(line for line in text.splitlines() if line.strip().startswith(start))
            self.edit(markdown, whole, "")
        return self.measure(prepared, markdown, log)

    def test_a_whole_conversion_passes_and_names_what_it_did_not_judge(self):
        code, line = self.convert()
        self.assertEqual(code, 0)
        self.assertEqual(line("front matter"), "front matter title=present authors=present")
        self.assertEqual(line("abstract"), "abstract judged share=1.000 floor=0.5")
        self.assertRegex(line("sections judged"), r"^sections judged=3 lowest=(1\.000|0\.9\d\d) floor=0\.5 below=0:$")
        self.assertRegex(line("sections not judged"), r"^sections not judged=2 share-of-source=0\.0")
        self.assertTrue(line("sections not judged").endswith("limit=0.25: 4 " + self.NOT_JUDGED), line("sections not judged"))

    def test_a_missing_section_fails_and_is_named_apart_from_its_namesake(self):
        code, line = self.convert(removed=["A second screen"])
        self.assertEqual(code, 1)
        self.assertEqual(line("sections judged"), 'sections judged=3 lowest=0.000 floor=0.5 below=1: 3 "Results" (0.000)')

    def test_a_section_without_half_its_prose_fails(self):
        code, line = self.convert(removed=["Division dilutes"])
        self.assertEqual(code, 1)
        self.assertRegex(line("sections judged"), r'below=1: 2 "Results" \(0\.4\d\d\)$')

    def test_a_source_mostly_unjudged_fails(self):
        equations = "\\section{More identities}\n" + "\\[ a + b = c \\]\n" * 200
        code, line = self.convert(appended(equations))
        self.assertEqual(code, 1)
        self.assertTrue(line("sections judged").endswith(" below=0:"), line("sections judged"))
        self.assertIn('6 "More identities" (0 words of prose)', line("sections not judged"))
        self.assertRegex(line("sections not judged"), r"share-of-source=0\.[5-9]")

    def test_headings_from_an_unknown_command_leave_no_section_judged_and_fail(self):
        source = self.fixture("sections")
        main = os.path.join(source, "main.tex")
        with open(main, encoding="utf-8") as f:
            text = f.read().replace("\\section{", "\\topic{")
        with open(main, "w", encoding="utf-8") as f:
            f.write(text.replace("\\begin{document}", "\\newcommand{\\topic}[1]{\\section{#1}}\n\\begin{document}"))
        self.edit(main, "\\end{document}", "\\section*{References}\n\\end{document}")
        _, _, prepared = self.prepass(source)
        _, markdown, log = self.pandoc(source, prepared, "--standalone", "--verbose")
        code, line = self.measure(prepared, markdown, log)
        self.assertEqual(code, 1)
        self.assertTrue(line("sections none judged:"))
        self.assertTrue(line("sections not judged").endswith(': 1 "References" (judged by citations)'))

    def test_a_missing_abstract_fails_though_a_section_repeats_it(self):
        _, prepared, markdown, log = self.convert_fixture("sections")
        with open(markdown, encoding="utf-8") as f:
            whole = f.read()
        with open(markdown, "w", encoding="utf-8") as f:
            f.write(re.sub(r"(?m)^abstract: .*\n(?:  .*\n|\n)*", "", whole))
        code, line = self.measure(prepared, markdown, log)
        self.assertEqual(code, 1)
        self.assertEqual(line("abstract"), "abstract judged share=0.000 floor=0.5")

    def test_an_abstract_command_pandoc_skips_fails(self):
        code, line = self.convert(("\\begin{abstract}", "\\abstract{"), ("\\end{abstract}", "}"))
        self.assertEqual(code, 1)
        self.assertEqual(line("abstract"), "abstract judged share=0.000 floor=0.5")

    def test_missing_authors_fail(self):
        code, line = self.convert(("\\author{Ada Quill}", ""))
        self.assertEqual(code, 1)
        self.assertEqual(line("front matter"), "front matter title=present authors=absent")


class Arguments(unittest.TestCase):
    def test_a_missing_argument_is_an_error_not_a_skipped_measure(self):
        argv = ["python3", os.path.join(SCRIPTS, "check_latex_conversion.py"), "--markdown", "out.md", "--pdf-text", "pdf.txt", "--pandoc-log", "log"]
        run = subprocess.run(argv, capture_output=True, text=True)
        self.assertEqual(run.returncode, 2)
        self.assertIn("required: --source", run.stderr)

if __name__ == "__main__":
    unittest.main(verbosity=2)
