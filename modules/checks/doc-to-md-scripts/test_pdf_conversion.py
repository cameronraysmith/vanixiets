"""check_pdf_conversion.py on invented PDF text and markdown: each measure and
each hint fires on a damaged text and stays silent on the whole one."""

import os
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = os.environ["DOC_TO_MD_SCRIPTS"]

FIRST = [
    "Every invented toggle keeps its state until promoter noise overwhelms the repression.",
    "Larger cells average that noise away before any transition between states can complete.",
    "Division dilutes every repressor protein and therefore shortens the invented dwell times.",
]
SECOND = [
    "Weaker operator sites raise the switching rate without moving either stable state.",
    "Stronger sites have the opposite effect and remove switching from the observation window.",
    "Daughter cells settle their state afresh whenever the mother passes on few proteins.",
]
FORMULA = "$$A \\begin{array}{c} \\xrightarrow{r} \\\\ \\leq \\\\ \\xleftarrow{f} \\end{array} B \\tag{2}$$"
PANELS = "| x | y |\n|---|---|\n| 1 | 2 |\n| (a) | (b) |\n\nFigure 1: Two invented tables.\n\nFigure 1(a) and Figure 1(b) differ."

SIZES = "Pages:           2\nPage    1 size:  468 x 702 pts\nPage    1 rot:   0\nPage    2 size:  468 x 702 pts\nPage    2 rot:   0\n"
TABLE = (
    "page   num  type   width height color comp bpc  enc interp  object ID x-ppi y-ppi size ratio\n"
    "--------------------------------------------------------------------------------------------\n"
)


def image(page, width, height, kind="image"):
    """A row of pdfimages -list for an image of that many points."""
    return f"   {page}     0 {kind}    {width * 300 // 72}  {height * 300 // 72}  gray    1   1  ccitt  no       280  0   300   300 49.4K 7.1%\n"


class PdfConversion(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def check(self, markdown, pdf_extra="", images=SIZES + TABLE):
        """Exit status and output for the markdown against a PDF of two pages
        of prose, whose second also holds the extra text."""
        paths = []
        pdf = "\n".join(FIRST) + "\f" + "\n".join(SECOND) + "\n" + pdf_extra
        for name, text in (("doc.md", markdown), ("doc.txt", pdf), ("doc.images", images)):
            paths.append(os.path.join(self.tmp, name))
            with open(paths[-1], "w", encoding="utf-8") as f:
                f.write(text)
        run = self.run_on(*paths)
        self.assertEqual(run.stderr, "")
        return run.returncode, run.stdout

    def run_on(self, markdown, pdf_text, images, pdf=b"%PDF-1.7\n", name="doc.pdf"):
        source = os.path.join(self.tmp, name)
        with open(source, "wb") as f:
            f.write(pdf)
        argv = ["python3", os.path.join(SCRIPTS, "check_pdf_conversion.py"), "--pdf", source]
        argv += ["--markdown", markdown, "--pdf-text", pdf_text, "--pdf-images", images]
        return subprocess.run(argv, capture_output=True, text=True)

    def whole(self, extra=""):
        return " ".join(FIRST) + "\n\n" + " ".join(SECOND) + "\n\n" + extra + "\n"

    def test_a_whole_conversion_passes(self):
        code, out = self.check(self.whole(FORMULA + "\n\n" + PANELS), "(2)\nA \u2264 B\n")
        self.assertEqual(code, 0, out)
        self.assertIn("pages judged=2 lowest=1.00 floor=0.5 below=0:", out)
        self.assertIn("equation numbers pdf=1 missing=0:", out)
        self.assertTrue(out.endswith("look at these=0\nresult=passed\n"), out)

    def test_a_lost_page_is_named(self):
        code, out = self.check(" ".join(FIRST))
        self.assertEqual(code, 1)
        self.assertIn("below=1: 2 (0.00)", out)
        self.assertTrue(out.endswith("result=failed: pages\n"), out)

    def test_a_pdf_without_text_is_no_pass(self):
        self.check(self.whole())
        run = self.run_on(os.path.join(self.tmp, "doc.md"), os.devnull, os.path.join(self.tmp, "doc.images"))
        self.assertEqual(run.returncode, 3)
        self.assertIn("no page could be judged", run.stdout)

    def test_a_scan_is_never_passed(self):
        for rows in (image(1, 468, 702) + image(2, 468, 702), "".join(image(page, 468, 234) for page in (1, 1, 1, 2, 2, 2))):
            code, out = self.check(self.whole(), images=SIZES + TABLE + rows)
            self.assertEqual(code, 3)
            self.assertIn("scanned pages=2 of 2: 1-2\n", out)
            self.assertIn("result=not checked: scanned pages 1-2,", out)
            self.assertNotIn("passed", out)

    def test_a_few_scanned_pages_are_named_and_keep_the_check_from_passing(self):
        sizes = "".join(f"Page {page:4} size:  468 x 702 pts\n" for page in range(1, 101))
        rows = "".join(image(page, 468, 702) for page in [3, *range(41, 81)])
        code, out = self.check(self.whole(), images=sizes + TABLE + rows)
        self.assertEqual(code, 3)
        self.assertIn("scanned pages=41 of 100: 3 41-80\n", out)
        self.assertIn("result=not checked: scanned pages 3 41-80,", out)

    def test_a_loss_in_a_scan_is_a_failure_and_not_only_unchecked(self):
        rows = SIZES + TABLE + image(1, 468, 702) + image(2, 468, 702)
        for markdown, measure in ((" ".join(FIRST), "pages"), (self.whole("[illegible]"), "illegible")):
            code, out = self.check(markdown, images=rows)
            self.assertEqual(code, 1)
            self.assertIn("scanned pages=2 of 2: 1-2\n", out)
            self.assertTrue(out.endswith(f"result=failed: {measure}\n"), out)

    def test_figures_and_masks_make_no_scanned_page(self):
        rows = image(1, 468, 400) + image(2, 300, 300) + image(2, 468, 702, "smask")
        code, out = self.check(self.whole(), images=SIZES + TABLE + rows)
        self.assertEqual(code, 0, out)
        self.assertIn("scanned pages=0 of 2:\n", out)

    def test_a_git_lfs_pointer_is_an_error_that_names_the_command(self):
        os.makedirs(os.path.join(self.tmp, "repo", ".git"))
        os.makedirs(os.path.join(self.tmp, "repo", "pdfs"))
        pointer = b"version https://git-lfs.github.com/spec/v1\noid sha256:" + b"0" * 64 + b"\nsize 1819669\n"
        run = self.run_on(os.devnull, os.devnull, os.devnull, pdf=pointer, name="repo/pdfs/doc.pdf")
        self.assertEqual(run.returncode, 2)
        self.assertIn("is a git-lfs pointer, not the PDF", run.stderr)
        self.assertIn(f"git -C {os.path.realpath(self.tmp)}/repo lfs pull --include=pdfs/doc.pdf", run.stderr)
        self.assertEqual(run.stdout, "")

    def test_a_list_without_page_sizes_is_an_error(self):
        self.check(self.whole())
        run = self.run_on(os.path.join(self.tmp, "doc.md"), os.path.join(self.tmp, "doc.txt"), os.devnull)
        self.assertEqual(run.returncode, 2)
        self.assertIn("has no page sizes", run.stderr)

    def test_a_mark_for_text_that_could_not_be_read_fails(self):
        for mark in ("[illegible]", "\\[Illegible text\\]", "(unreadable)", "[unclear]", "[garbled]", "\\[?\\]", "[?]", "\ufffd"):
            code, out = self.check(self.whole(mark))
            self.assertEqual(code, 1, mark)
            self.assertIn("illegible=1: line 5\n", out)
            self.assertTrue(out.endswith("result=failed: illegible\n"), out)

    def test_the_words_themselves_and_a_mark_the_pdf_prints_are_no_loss(self):
        code, out = self.check(self.whole("The hand is illegible (unclear) here [illegible], as [?] says."), "The hand is illegible (unclear) here [illegible], as [?] says.\n")
        self.assertEqual(code, 0, out)
        self.assertIn("illegible=0:\n", out)

    def test_a_missing_equation_number_is_named_though_the_text_refers_to_it(self):
        text = self.whole("$$a = b \\quad (1)$$\n\nBy (2) and rule (2) above, and with\n\n| $c$ | (3) |")
        code, out = self.check(text, "(1)\n(2)\n(3)\n")
        self.assertEqual(code, 1)
        self.assertIn("equation numbers pdf=3 missing=1: (2)\n", out)

    def test_filler_in_a_formula_fails(self):
        for filler in ("\\quad " * 12, "a <br> b"):
            code, out = self.check(self.whole(f"$$x\n{filler}\n= y$$"))
            self.assertEqual(code, 1)
            self.assertIn("filler=1: line 6\n", out)

    def test_ordinary_spacing_long_paragraphs_and_table_breaks_are_no_filler(self):
        paragraph = "An invented paragraph of many words. " * 100
        code, out = self.check(self.whole(f"$$x \\quad \\quad \\quad y$$\n\n{paragraph}\n\n| one $a$<br>two $b$ | three |"))
        self.assertEqual(code, 0, out)
        self.assertIn("filler=0:", out)

    def test_harpoons_read_as_arrows_are_to_be_looked_at_and_no_pass(self):
        pdf = "A \u21c0 B\nC \u21c0 D\nE \u2192 F\n"
        code, out = self.check(self.whole("$A \\rightharpoonup B$\n\n$C \\rightarrow D$\n\n$E \\rightarrow F$"), pdf)
        self.assertEqual(code, 3)
        self.assertIn("harpoon read as arrow? harpoon pdf=2 markdown=1, arrow pdf=1 markdown=2: lines 7 9\n", out)
        self.assertNotIn("passed", out)
        code, out = self.check(self.whole("$A \\rightharpoonup B$\n\n$C \\xrightharpoonup{f} D$\n\n$E \\rightarrow F$"), pdf)
        self.assertEqual(code, 0, out)

    def test_element_of_read_as_epsilon_is_to_be_looked_at(self):
        pdf = "a \u2208 S\nb \u2208 S\n\u03b5 > 0\n"
        code, out = self.check(self.whole("$a \\in S$, $b \\epsilon S$, $\\varepsilon > 0$"), pdf)
        self.assertEqual(code, 3)
        self.assertIn("element-of read as epsilon? element-of pdf=2 markdown=1, epsilon pdf=1 markdown=2: lines 5\n", out)
        code, out = self.check(self.whole("$a \\in S$, $b \\in S$, $\\varepsilon > 0$"), pdf)
        self.assertEqual(code, 0, out)

    def test_more_tops_than_the_pdf_prints_are_to_be_looked_at(self):
        code, out = self.check(self.whole("$\\top$ and $\\top A$"), "\u22a4 and T A\n")
        self.assertEqual(code, 3)
        self.assertIn("another letter read as top? top pdf=1 markdown=2: lines 5\n", out)

    def test_a_diagram_with_two_arrows_one_way_is_to_be_looked_at(self):
        code, out = self.check(self.whole(FORMULA.replace("xleftarrow", "xrightarrow")), "(2)\n")
        self.assertEqual(code, 3)
        self.assertIn("both arrows of a diagram point the same way: lines 5\n", out)

    def test_a_named_sub_panel_without_its_label_is_to_be_looked_at(self):
        code, out = self.check(self.whole(PANELS.replace("| (a) | (b) |", "| (a) | |")))
        self.assertEqual(code, 3)
        self.assertIn("sub-panels named but not labelled in the figure: Figure 1 (b), line 10\n", out)

    def test_sub_panels_in_an_image_are_named_as_not_judged(self):
        code, out = self.check(self.whole("![](a_img.jpg)\n\nFigure 1: Invented (a) rates and (b) states."))
        self.assertEqual(code, 0, out)
        self.assertIn("sub-panels not judged, in an image=1: Figure 1 (a,b)\n", out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
