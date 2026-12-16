"""strip_figure_text.py on an invented Datalab markdown and JSON pair."""

import json
import os
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = os.environ["DOC_TO_MD_SCRIPTS"]


def figure(source, *texts):
    paragraphs = "".join(f'<p class="img-text">{t}</p>' for t in texts)
    return {"block_type": "Figure", "html": f'<img src="{source}"/>{paragraphs}'}


class StripFigureText(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def strip(self, markdown, blocks):
        md, js = os.path.join(self.tmp, "doc.md"), os.path.join(self.tmp, "doc.json")
        with open(md, "w") as f:
            f.write(markdown)
        with open(js, "w") as f:
            json.dump({"children": [{"block_type": "Page", "children": blocks}]}, f)
        run = subprocess.run(["python3", os.path.join(SCRIPTS, "strip_figure_text.py"), md, js], capture_output=True, text=True)
        with open(md) as f:
            return run.returncode, run.stdout.strip(), f.read()

    def test_text_derived_from_a_figure_goes_and_its_link_and_caption_stay(self):
        markdown = "Intro.\n\n![](a_img.jpg)\n\nTime (h)\n\nA plot of invented expression rising &amp; falling\n\nFigure 1: The paper's own caption.\n\nNext."
        code, out, text = self.strip(markdown, [figure("a_img.jpg", "Time (h)", "A plot of invented expression rising &amp;amp; falling")])
        self.assertEqual((code, out), (0, "removed=2 unmatched=0"))
        self.assertEqual(text, "Intro.\n\n![](a_img.jpg)\n\nFigure 1: The paper's own caption.\n\nNext.")

    def test_a_figure_without_derived_text_changes_nothing(self):
        markdown = "![](a_img.jpg)\n\nFigure 1: Caption."
        code, out, text = self.strip(markdown, [{"block_type": "Figure", "html": '<img src="a_img.jpg"/>'}])
        self.assertEqual((code, out, text), (0, "removed=0 unmatched=0", markdown))

    def test_text_that_does_not_follow_its_link_is_left_and_counted(self):
        markdown = "![](a_img.jpg)\n\nFigure 1: Caption.\n\nTime (h)"
        code, out, text = self.strip(markdown, [figure("a_img.jpg", "Time (h)", "Expression")])
        self.assertEqual((code, out, text), (1, "removed=0 unmatched=2", markdown))

    def test_a_figure_whose_link_is_missing_is_counted(self):
        markdown = "No image here.\n\nTime (h)"
        code, out, text = self.strip(markdown, [figure("b_img.jpg", "Time (h)")])
        self.assertEqual((code, out, text), (1, "removed=0 unmatched=1", markdown))


if __name__ == "__main__":
    unittest.main(verbosity=2)
