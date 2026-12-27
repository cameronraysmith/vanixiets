"""check_image_links.py on markdown files that show images in every form."""

import os
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = os.environ["DOC_TO_MD_SCRIPTS"]


class ImageLinks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.tmp, "sections"))
        os.makedirs(os.path.join(self.tmp, "figs"))
        for name in ("a.png", "b.pdf", "c d.png"):
            open(os.path.join(self.tmp, "figs", name), "w").close()

    def tearDown(self):
        shutil.rmtree(self.tmp)

    def check(self, text):
        with open(os.path.join(self.tmp, "sections", "01.md"), "w", encoding="utf-8") as f:
            f.write(text)
        argv = ["python3", os.path.join(SCRIPTS, "check_image_links.py"), "sections/01.md"]
        run = subprocess.run(argv, cwd=self.tmp, capture_output=True, text=True)
        return run.returncode, run.stdout.strip()

    def test_links_of_every_form_resolve(self):
        text = (
            "![A caption [1] with brackets](../figs/a.png){width=50%}\n![](<../figs/c d.png>) ![](../figs/c%20d.png)\n"
            '<figure>\n<embed src="../figs/b.pdf"\nstyle="width:75%" />\n<img\nsrc="../figs/a.png" /></figure>\n![](https://example.invalid/x.png)\n'
        )
        self.assertEqual(self.check(text), (0, "image links=5 missing=0:"))

    def test_a_missing_image_in_html_fails(self):
        for tag in ("embed", "img"):
            code, out = self.check(f'<figure>\n<{tag} src="figs/b.pdf" />\n</figure>\n')
            self.assertEqual((code, out), (1, "image links=1 missing=1: sections/01.md: figs/b.pdf"))

    def test_a_missing_image_in_markdown_fails(self):
        self.assertEqual(self.check("![x](no.png)"), (1, "image links=1 missing=1: sections/01.md: no.png"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
