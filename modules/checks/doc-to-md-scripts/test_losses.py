"""What pandoc drops from an arXiv source without a word, and the repairs of
latex_prepass.py and pandoc-prelude.tex, on an invented elsarticle source."""

import os
import subprocess
import unittest

from test_bibliography import SCRIPTS, Source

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
        argv = ["python3", os.path.join(SCRIPTS, "check_latex_conversion.py"), "--markdown", markdown, "--pandoc-log", log, "--pdf-text", pdf]
        run = subprocess.run(argv, capture_output=True, text=True)
        return run.returncode, run.stdout.splitlines()

    def test_the_repairs_are_counted(self):
        source = self.fixture("losses")
        self.prepass(source)
        self.assertIn("latex_prepass: repaired item-labels=3 wide-tables=2", self.messages)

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


if __name__ == "__main__":
    unittest.main(verbosity=2)
