"""Each rule of find-reference-pdf against its own synthetic library. Every
name below is invented; FIND_REFERENCE_PDF names the program under test."""

import os
import shutil
import subprocess
import tempfile
import unittest

PROGRAM = os.environ["FIND_REFERENCE_PDF"]
DRIVE = os.path.join("Library", "CloudStorage", "{}", "My Drive", "Paperpile", "All Papers")


def write_pdf(path, pages):
    body = {
        1: b"<< /Type /Catalog /Pages 2 0 R >>",
        3: b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    }
    kids = []
    for i, text in enumerate(pages):
        page, content = 4 + 2 * i, 5 + 2 * i
        kids.append(b"%d 0 R" % page)
        stream = b"BT /F1 12 Tf 72 720 Td (" + text.encode("ascii") + b") Tj ET"
        body[page] = b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 3 0 R >> >> /Contents %d 0 R >>" % content
        body[content] = b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream"
    body[2] = b"<< /Type /Pages /Kids [" + b" ".join(kids) + b"] /Count %d >>" % len(pages)
    out = bytearray(b"%PDF-1.4\n")
    offsets = {}
    for number in sorted(body):
        offsets[number] = len(out)
        out += b"%d 0 obj\n" % number + body[number] + b"\nendobj\n"
    xref, size = len(out), max(body) + 1
    out += b"xref\n0 %d\n0000000000 65535 f \n" % size
    for number in range(1, size):
        out += b"%010d 00000 n \n" % offsets[number]
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (size, xref)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(out)


class Library(unittest.TestCase):
    def setUp(self):
        self.tmp = os.path.realpath(tempfile.mkdtemp())
        self.home = os.path.join(self.tmp, "home")
        self.root = os.path.join(self.tmp, "library")
        os.makedirs(self.home)
        os.makedirs(self.root)

    def tearDown(self):
        for directory, children, _ in os.walk(self.tmp):
            for child in children:
                os.chmod(os.path.join(directory, child), 0o700)
        shutil.rmtree(self.tmp)

    def add(self, name, pages=("Journal of Invented Results",), root=None):
        path = os.path.join(root or self.root, name[0].upper(), name)
        write_pdf(path, list(pages))
        return path

    def run_finder(self, *args, env=None, root=True):
        environment = {"PATH": os.environ["PATH"], "HOME": self.home}
        environment.update(env or {})
        argv = [PROGRAM] + (["--root", self.root] if root else []) + list(args)
        run = subprocess.run(argv, capture_output=True, text=True, env=environment)
        lines = [line.split("\t") for line in run.stdout.splitlines()]
        return run.returncode, lines, run.stderr

    def find(self, author, title, year=None, **kwargs):
        args = ["--author", author, "--title", title] + (["--year", year] if year else [])
        return self.run_finder(*args, **kwargs)


class Matching(Library):
    def test_a_composed_surname_finds_a_decomposed_file_name(self):
        path = self.add("Mu\u0308ller et al. 2021 - Spectral methods for invented chemical networks.pdf")
        code, lines, _ = self.find("M\u00fcller", "Spectral methods for invented chemical networks", "2021")
        self.assertEqual(code, 0)
        self.assertEqual(lines, [["main", "1", "other", "2021", path]])

    def test_a_surname_matches_whole_tokens_only(self):
        self.add("Lin et al. 2020 - Gene regulation in invented tissues.pdf")
        path = self.add("Li and Wong 2020 - Gene regulation in invented tissues.pdf")
        code, lines, _ = self.find("Li", "Gene regulation in invented tissues", "2020")
        self.assertEqual(code, 0)
        self.assertEqual([line[-1] for line in lines], [path])

    def test_a_truncated_title_of_four_tokens_is_strong(self):
        path = self.add("Okafor et al. 2019 - A theory of synthetic oscillators.pdf")
        code, lines, _ = self.find("Okafor", "A theory of synthetic oscillators in growing colonies", "2019")
        self.assertEqual(code, 0)
        self.assertEqual(lines[0][0], "main")
        self.assertEqual(lines[0][-1], path)

    def test_a_shorter_prefix_is_only_weak(self):
        path = self.add("Okafor 2019 - Synthetic oscillators.pdf")
        code, lines, _ = self.find("Okafor", "Synthetic oscillators in growing colonies", "2019")
        self.assertEqual(code, 1)
        self.assertEqual(lines, [["weak", "1.00", "2019", path]])

    def test_equal_short_titles_are_strong(self):
        path = self.add("Okafor 2019 - Synthetic oscillators.pdf")
        code, lines, _ = self.find("Okafor", "Synthetic oscillators!", "2019")
        self.assertEqual(code, 0)
        self.assertEqual(lines[0][-1], path)

    def test_weak_needs_sixty_percent_of_the_shorter_title(self):
        near = self.add("Tanaka 2018 - Alpha beta gamma delta epsilon.pdf")
        self.add("Tanaka 2018 - Alpha beta zeta eta theta.pdf")
        code, lines, _ = self.find("Tanaka", "Alpha beta gamma iota kappa", "2018")
        self.assertEqual(code, 1)
        self.assertEqual(lines, [["weak", "0.60", "2018", near]])

    def test_a_year_letter_is_ignored(self):
        path = self.add("Novak 2025a - Invented title for the year letter case.pdf")
        code, lines, _ = self.find("Novak", "Invented title for the year letter case", "2025")
        self.assertEqual(code, 0)
        self.assertEqual(lines[0][3:], ["2025", path])

    def test_a_file_without_a_year_matches_and_is_marked(self):
        path = self.add("Abara and Bell - Invented title without any year.pdf")
        code, lines, _ = self.find("Abara", "Invented title without any year", "2011")
        self.assertEqual(code, 0)
        self.assertEqual(lines[0][3:], ["noyear", path])

    def test_a_title_that_matches_one_year_off_is_a_candidate(self):
        path = self.add("Budiu et al. 2022 - DBSP - Automatic incremental view maintenance for rich query languages.pdf")
        code, lines, _ = self.find("Budiu", "DBSP automatic incremental view maintenance", "2023")
        self.assertEqual((code, lines), (2, [["candidate", "1", "other", "2022", path]]))

    def test_shared_words_are_a_candidate_where_the_title_does_not_begin_with_them(self):
        path = self.add("Budiu et al. 2022 - DBSP - Automatic incremental view maintenance for rich query languages.pdf")
        code, lines, _ = self.find("Budiu", "DBSP automatic incremental view maintenance")
        self.assertEqual((code, lines), (0, [["main", "1", "other", "2022", path]]))
        for title in ("Automatic incremental view maintenance", "DBSP incremental view maintenance"):
            for year in (None, "2022", "2023"):
                with self.subTest(title=title, year=year):
                    code, lines, _ = self.find("Budiu", title, year)
                    self.assertEqual((code, lines), (2, [["candidate", "1", "other", "2022", path]]))

    def test_three_years_off_needs_every_word_of_the_title(self):
        path = self.add("Abara 2017 - Invented title with another year.pdf")
        self.add("Abara 2017 - Invented title with another ending.pdf")
        code, lines, _ = self.find("Abara", "Invented title with another year", "2020")
        self.assertEqual((code, lines), (2, [["candidate", "1", "other", "2017", path]]))

    def test_a_near_miss_is_reported_one_year_off_and_not_two(self):
        near = self.add("Tanaka 2018 - Alpha beta gamma delta epsilon.pdf")
        self.add("Tanaka 2017 - Alpha beta gamma delta epsilon.pdf")
        code, lines, stderr = self.find("Tanaka", "Alpha beta gamma iota kappa", "2019")
        self.assertEqual((code, lines), (1, [["weak", "0.60", "2018", near]]))
        self.assertIn("Tanaka 2019", stderr)

    def test_a_file_of_the_right_year_replaces_a_candidate_of_the_next(self):
        neighbour = self.add("Abara 2017 - Invented title with another year.pdf")
        code, lines, _ = self.find("Abara", "Invented title with another year", "2018")
        self.assertEqual((code, lines), (2, [["candidate", "1", "other", "2017", neighbour]]))
        right = self.add("Abara 2018 - Invented title with another year.pdf")
        code, lines, _ = self.find("Abara", "Invented title with another year", "2018")
        self.assertEqual((code, lines), (0, [["main", "1", "other", "2018", right]]))

    def test_candidates_of_the_right_year_come_first(self):
        far = self.add("Abara 2014 - Invented title with another year.pdf")
        neighbour = self.add("Abara 2017 - Invented title with another year.pdf")
        right = self.add("Abara 2018 - On an invented title with another year.pdf")
        code, lines, _ = self.find("Abara", "Invented title with another year", "2018")
        self.assertEqual(code, 2)
        self.assertEqual([line[-1] for line in lines], [right, neighbour, far])

    def test_a_one_word_title_makes_no_candidates(self):
        near = [self.add(f"Abara 2017 - {title}.pdf") for title in ("Invented oscillators", "Oscillators in tissue", "Synthetic oscillators")]
        self.add("Abara 2014 - Noisy oscillators.pdf")
        code, lines, _ = self.find("Abara", "Oscillators", "2018")
        self.assertEqual((code, lines), (1, [["weak", "1.00", "2017", path] for path in near]))

    def test_another_author_with_the_same_title_is_no_candidate(self):
        path = self.add("Abara 2017 - Invented title with another year.pdf")
        self.add("Bell and Abara 2017 - Invented title with another year.pdf")
        self.add("Bell 2018 - Invented title with another year.pdf")
        code, lines, _ = self.find("Abara", "Invented title with another year", "2018")
        self.assertEqual((code, lines), (2, [["candidate", "1", "other", "2017", path]]))

    def test_a_supplement_is_paired_with_a_candidate_of_another_year(self):
        main = self.add("Ferro 2022 - Invented noise in transcription.pdf")
        supplement = self.add("Ferro 2022 - Invented noise in transcription-supplement.pdf")
        code, lines, _ = self.find("Ferro", "Invented noise in transcription", "2023")
        self.assertEqual((code, lines), (2, [["candidate", "1", "other", "2022", main], ["supplement", main, supplement]]))

    def test_a_published_version_and_a_preprint_are_both_reported(self):
        preprint = self.add(
            "Moreau et al. 2024 - Invented dynamics of cell fate.pdf",
            pages=("arXiv:2401.01234v2 [q-bio.MN] 3 Jan 2024", "two", "three"),
        )
        published = self.add(
            "Moreau et al. 2024 - Invented dynamics of cell fate (1).pdf",
            pages=("Journal of Invented Biology 12 (2024)", "two"),
        )
        code, lines, _ = self.find("Moreau", "Invented dynamics of cell fate", "2024")
        self.assertEqual(code, 2)
        self.assertEqual(
            sorted(lines),
            sorted([
                ["candidate", "3", "arxiv", "2024", preprint],
                ["candidate", "2", "other", "2024", published],
            ]),
        )

    def test_a_supplement_is_paired_with_its_main_file(self):
        main = self.add("Ferro et al. 2022 - Invented noise in transcription.pdf")
        supplement = self.add("Ferro et al. 2022 - Invented noise in transcription-supplement.pdf")
        code, lines, _ = self.find("Ferro", "Invented noise in transcription", "2022")
        self.assertEqual(code, 0)
        self.assertEqual(lines, [["main", "1", "other", "2022", main], ["supplement", main, supplement]])

    def test_an_uppercase_extension_and_a_dash_in_the_title(self):
        path = self.add("Quist 2016 - Fitting - a guide to invented models.PDF")
        with open(os.path.join(self.root, "Q", "Quist 2016 - Fitting - a guide to invented models.docx"), "w") as f:
            f.write("not a pdf")
        code, lines, _ = self.find("Quist", "Fitting - a guide to invented models", "2016")
        self.assertEqual(code, 0)
        self.assertEqual([line[-1] for line in lines], [path])

    @unittest.skipIf(os.geteuid() == 0, "root reads an unreadable directory")
    def test_an_unreadable_directory_is_a_warning(self):
        path = self.add("Quist 2016 - Invented title beside a locked folder.pdf")
        self.add("Ross 2016 - Invented title inside a locked folder.pdf")
        os.chmod(os.path.join(self.root, "R"), 0)
        code, lines, stderr = self.find("Quist", "Invented title beside a locked folder", "2016")
        self.assertEqual(code, 0)
        self.assertEqual([line[-1] for line in lines], [path])
        self.assertIn("find-reference-pdf: warning:", stderr)


class Root(Library):
    def test_no_root_names_the_three_ways(self):
        code, _, stderr = self.find("Abara", "Anything", root=False)
        self.assertEqual(code, 3)
        for way in ("--root", "FIND_REFERENCE_PDF_ROOT", os.path.join(self.home, ".config", "find-reference-pdf", "root")):
            self.assertIn(way, stderr)

    def test_a_relative_root_is_refused(self):
        code, _, stderr = self.find("Abara", "Anything", root=False, env={"FIND_REFERENCE_PDF_ROOT": "library"})
        self.assertEqual(code, 3)
        self.assertIn("FIND_REFERENCE_PDF_ROOT", stderr)

    @unittest.skipIf(os.geteuid() == 0, "root reads an unreadable directory")
    def test_an_unreadable_root_is_refused(self):
        self.add("Abara 2017 - Invented title in a locked library.pdf")
        os.chmod(self.root, 0)
        code, lines, stderr = self.find("Abara", "Invented title in a locked library", "2017")
        self.assertEqual((code, lines), (3, []))
        self.assertIn("the library root from --root is not readable", stderr)

    def configure(self, path):
        config = os.path.join(self.home, ".config", "find-reference-pdf")
        os.makedirs(config, exist_ok=True)
        with open(os.path.join(config, "root"), "w") as f:
            f.write(path + "\n")

    def test_the_configuration_file_is_read(self):
        path = self.add("Abara 2017 - Invented configured title.pdf")
        self.configure(self.root)
        code, lines, _ = self.find("Abara", "Invented configured title", root=False)
        self.assertEqual((code, lines[0][-1]), (0, path))

    def test_the_environment_overrides_the_file_and_root_overrides_both(self):
        other = os.path.join(self.tmp, "other")
        third = os.path.join(self.tmp, "third")
        self.add("Abara 2017 - Invented configured title.pdf")
        in_other = self.add("Abara 2017 - Invented configured title.pdf", root=other)
        in_third = self.add("Abara 2017 - Invented configured title.pdf", root=third)
        self.configure(self.root)
        env = {"FIND_REFERENCE_PDF_ROOT": other}
        code, lines, _ = self.find("Abara", "Invented configured title", root=False, env=env)
        self.assertEqual((code, lines[0][-1]), (0, in_other))
        code, lines, _ = self.run_finder(
            "--root", third, "--author", "Abara", "--title", "Invented configured title", root=False, env=env
        )
        self.assertEqual((code, lines[0][-1]), (0, in_third))

    def drive(self, account):
        path = os.path.join(self.home, DRIVE.format(account))
        os.makedirs(path)
        return path

    def test_the_one_drive_folder_is_used(self):
        drive = self.drive("GoogleDrive-reader@example.invalid")
        path = self.add("Abara 2017 - Invented title in a drive.pdf", root=drive)
        code, lines, _ = self.find("Abara", "Invented title in a drive", root=False)
        self.assertEqual((code, lines[0][-1]), (0, path))

    def test_two_drive_folders_are_refused_without_naming_either(self):
        self.drive("GoogleDrive-reader@example.invalid")
        self.drive("GoogleDrive-writer@example.invalid")
        code, _, stderr = self.find("Abara", "Anything", root=False)
        self.assertEqual(code, 3)
        self.assertIn("more than one directory matches", stderr)
        self.assertNotIn("example.invalid", stderr)

    def test_no_drive_folder_is_refused(self):
        os.makedirs(os.path.join(self.home, "Library", "CloudStorage", "OneDrive-Invented"))
        code, _, stderr = self.find("Abara", "Anything", root=False)
        self.assertEqual(code, 3)
        self.assertIn("no directory matches", stderr)

    def test_a_configured_root_overrides_the_drive_folders(self):
        self.drive("GoogleDrive-reader@example.invalid")
        self.drive("GoogleDrive-writer@example.invalid")
        path = self.add("Abara 2017 - Invented configured title.pdf")
        code, lines, _ = self.find("Abara", "Invented configured title", root=False, env={"FIND_REFERENCE_PDF_ROOT": self.root})
        self.assertEqual((code, lines[0][-1]), (0, path))


class Usage(Library):
    def test_a_missing_title_is_a_usage_error(self):
        code, _, _ = self.run_finder("--author", "Abara")
        self.assertEqual(code, 64)

    def test_a_year_must_have_four_digits(self):
        code, _, _ = self.find("Abara", "Anything", "17")
        self.assertEqual(code, 64)


if __name__ == "__main__":
    unittest.main(verbosity=2)
