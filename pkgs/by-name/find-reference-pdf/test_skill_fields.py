"""The doc-to-md-cmd skill states find-reference-pdf's exit statuses and
record fields; this compares that text with the finder's real output on a
synthetic library. DOC_TO_MD_CMD_SKILL names the skill file."""

import os
import re
import unittest

from test_find_reference_pdf import Library

SKILL = os.environ["DOC_TO_MD_CMD_SKILL"]


def stated():
    with open(SKILL, encoding="utf-8") as f:
        text = f.read()
    fields = {}
    block = re.search(r"```text\n(.*?)```", text, re.DOTALL).group(1)
    for line in block.splitlines():
        kind, *names = line.split()
        fields[kind] = names
    exits = {}
    for code, records in re.findall(r"^\|\s*(\d+)\s*\|[^|]*\|([^|]*)\|\s*$", text, re.MULTILINE):
        exits[int(code)] = set(re.findall(r"`([a-z-]+)`", records))
    provenance = set(re.findall(r"`([a-z]+)`", re.search(r"^`provenance` is (.*)$", text, re.MULTILINE).group(1)))
    return fields, exits, provenance


class SkillText(Library):
    def setUp(self):
        super().setUp()
        self.fields, self.exits, self.provenance = stated()

    def check(self, code, lines):
        self.assertIn(code, self.exits)
        for line in lines:
            kind = line[0]
            self.assertIn(kind, self.exits[code], f"exit {code} prints {kind}, which the skill does not list for it")
            self.assertEqual(len(line) - 1, len(self.fields[kind]), f"{kind} has {len(line) - 1} fields, the skill names {self.fields[kind]}")
            named = dict(zip(self.fields[kind], line[1:]))
            if "provenance" in named:
                self.assertIn(named["provenance"], self.provenance)
            if "year" in named:
                self.assertRegex(named["year"], r"^(\d{4}|noyear)$")

    def test_the_stated_exit_statuses_are_the_finders(self):
        self.assertEqual(set(self.exits), {0, 1, 2, 3, 64})

    def test_one_match_with_a_supplement(self):
        self.add("Ferro et al. 2022 - Invented noise in transcription.pdf")
        self.add("Ferro et al. 2022 - Invented noise in transcription-supplement.pdf")
        code, lines, _ = self.find("Ferro", "Invented noise in transcription", "2022")
        self.assertEqual(code, 0)
        self.assertEqual([line[0] for line in lines], ["main", "supplement"])
        self.check(code, lines)

    def test_several_matches(self):
        self.add("Moreau 2024 - Invented dynamics of cell fate.pdf", pages=("arXiv:2401.01234v2",))
        self.add("Moreau 2024 - Invented dynamics of cell fate (1).pdf")
        code, lines, _ = self.find("Moreau", "Invented dynamics of cell fate", "2024")
        self.assertEqual(code, 2)
        self.check(code, lines)

    def test_one_candidate_of_another_year(self):
        self.add("Moreau 2023 - Invented dynamics of cell fate.pdf")
        code, lines, _ = self.find("Moreau", "Invented dynamics of cell fate", "2024")
        self.assertEqual((code, [line[0] for line in lines]), (2, ["candidate"]))
        self.check(code, lines)

    def test_no_match_with_a_near_miss(self):
        self.add("Abara - Synthetic oscillators.pdf")
        code, lines, _ = self.find("Abara", "Synthetic oscillators in growing colonies", "2019")
        self.assertEqual((code, [line[0] for line in lines]), (1, ["weak"]))
        self.check(code, lines)

    def test_no_root_and_a_usage_error_print_no_records(self):
        code, lines, _ = self.find("Abara", "Anything", root=False)
        self.assertEqual((code, lines), (3, []))
        self.assertEqual(self.exits[3], set())
        code, lines, _ = self.run_finder("--author", "Abara")
        self.assertEqual((code, lines), (64, []))
        self.assertEqual(self.exits[64], set())


if __name__ == "__main__":
    unittest.main(verbosity=2)
