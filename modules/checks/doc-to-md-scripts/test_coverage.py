"""The two coverage measures of check_latex_conversion.py on invented PDF text
and markdown, without pandoc's conversion in between."""

import os
import shutil
import tempfile
import unittest

from test_bibliography import check_run

PARAGRAPH = "Stochastic switching flips the invented toggle between stable states whenever promoter noise overwhelms repression."
OTHER = "Division dilutes every repressor protein, which lengthens dwell times."


class Coverage(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def run_check(self, pdf_text, markdown):
        paths = {}
        for name, text in (("pdf.txt", pdf_text), ("out.md", markdown)):
            paths[name] = os.path.join(self.tmp, name)
            with open(paths[name], "w", encoding="utf-8") as f:
                f.write(text)
        run = check_run(self.tmp, paths["out.md"], pdf=paths["pdf.txt"])
        return run.returncode, run.stdout.splitlines()[1:]

    def test_a_lost_paragraph_of_repeated_words_lowers_recall_not_distinct(self):
        pdf = "\n".join([PARAGRAPH, OTHER, PARAGRAPH, PARAGRAPH])
        code, lines = self.run_check(pdf, f"{PARAGRAPH}\n\n{OTHER}\n")
        self.assertEqual(code, 1)
        self.assertEqual(lines[0], "coverage distinct=1.000 recall=0.458 pdf-words=48 floor=0.85")

    def test_extra_math_source_in_the_markdown_does_not_raise_recall(self):
        pdf = "\n".join([PARAGRAPH, OTHER, PARAGRAPH, PARAGRAPH])
        math = " ".join(["$$\\frac{\\alpha}{\\beta} \\sum_{i} \\mathrm{d}t$$"] * 20)
        code, lines = self.run_check(pdf, f"{PARAGRAPH}\n\n{OTHER}\n\n{math}\n")
        self.assertEqual(code, 1)
        self.assertEqual(lines[0], "coverage distinct=1.000 recall=0.458 pdf-words=48 floor=0.85")

    def test_the_arxiv_stamp_and_running_heads_are_not_counted(self):
        head = "Invented Journal of Toggles 12 (2024) 1-9"
        bodies = [PARAGRAPH, OTHER, "Repression returns once the noise subsides."]
        pages = [f"{head}\narXiv:2401.01234v2 [q-bio.MN] 3 Jan 2024\n{body}\nPage {n}" for n, body in enumerate(bodies, 1)]
        code, lines = self.run_check("\f".join(pages), "\n\n".join(bodies))
        self.assertEqual(code, 0)
        self.assertEqual(lines[:2], ["coverage distinct=1.000 recall=1.000 pdf-words=27 floor=0.85", "missing words=0:"])

    def test_line_end_hyphenation_matches_the_joined_word_or_both_parts(self):
        pdf = "the network of transcrip-\ntional regulators decides cell-\nfate choices"
        code, lines = self.run_check(pdf, "the network of transcriptional regulators decides cell-fate choices")
        self.assertEqual(code, 0)
        self.assertEqual(lines[:2], ["coverage distinct=1.000 recall=1.000 pdf-words=6 floor=0.85", "missing words=0:"])

    def test_ligatures_and_soft_hyphens_are_normalised(self):
        code, lines = self.run_check("the \ufb01nal regu\u00adlators", "the final regulators")
        self.assertEqual(lines[:2], ["coverage distinct=1.000 recall=1.000 pdf-words=2 floor=0.85", "missing words=0:"])

    def test_misses_on_short_lines_are_grouped_as_figure_like(self):
        pdf = f"{PARAGRAPH}\nTime (hours)\nExpression level\n{OTHER}"
        code, lines = self.run_check(pdf, f"{PARAGRAPH}\n{OTHER}\n")
        self.assertEqual(lines[1:3], ["missing words=0:", "missing figure-like words=4: expression(1) hours(1) level(1) time(1)"])

    def test_a_cut_list_of_misses_says_how_many_more_there_are(self):
        words = [f"invented{a}{b}" for a in "abcde" for b in "abcdefghi"]
        code, lines = self.run_check(" ".join(words), "nothing")
        self.assertEqual(code, 1)
        self.assertEqual(lines[1], "missing words=45: " + " ".join(f"{w}(1)" for w in words[:40]) + " and 5 more")

    def test_text_without_spaces_between_words_is_not_measured(self):
        code, lines = self.run_check("\u3053\u308c\u306f\u767a\u660e\u3055\u308c\u305f\u30c8\u30b0\u30eb\u3067\u3059\u3002" * 20, "x")
        self.assertEqual(code, 0)
        self.assertEqual(lines[:1], ["coverage skipped: the PDF text is mostly in a script written without spaces between words, which this measure cannot split into words"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
