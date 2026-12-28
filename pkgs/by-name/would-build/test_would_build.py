import json
import os
import unittest
import urllib.error

import would_build as wb


def drv(name="planted-1.0", system="x86_64-linux", inputs=(), **env):
    return {"name": name, "system": system, "outputs": {"out": {}}, "env": {"stdenv": "/s", **env}, "inputDrvs": dict.fromkeys(inputs, {})}


def path(name, digit="0"):
    return f"/nix/store/{digit * 32}-{name}.drv"


class Classification(unittest.TestCase):
    def test_planted(self):
        with open(os.environ["plantedJsonPath"]) as handle:
            planted = json.load(handle)
        self.assertGreater(len(planted), 20)
        for name, attrs in planted.items():
            fixed = {"hash": attrs["outputHash"]} if attrs.get("outputHash") else {}
            shown = {"name": attrs["name"], "args": attrs["args"], "outputs": {"out": fixed}}
            key = "structuredAttrs" if attrs.get("__structuredAttrs") else "env"
            with self.subTest(name):
                kind, detail = wb.classify({**shown, key: attrs})
                self.assertEqual(kind, name.split("-")[0])
                if name == "build-unclear":
                    self.assertEqual(detail, wb.UNCLEAR)
                elif kind == "build":
                    self.assertNotEqual(detail, wb.UNCLEAR)

    def test_only_a_fixed_hash_makes_a_download(self):
        for output, kind in (({"hash": "sha256-x", "hashAlgo": "sha256"}, "download"), ({"hashAlgo": "sha256"}, "build")):
            self.assertEqual(wb.classify({**drv(buildPhase="compile"), "outputs": {"out": output}})[0], kind)

    def test_a_tool_is_seen_only_where_a_command_starts(self):
        for text in ("cd x && /nix/store/x-go-1/bin/go build ./...", "if true; then make; fi", "CGO_ENABLED=0 go test ./..."):
            self.assertEqual(wb.classify(drv(buildCommand=text))[0], "build", text)
        for text in ("echo make it so", "cp cmake.txt $out", "ln -s ${x}/bin/go $out/bin/go"):
            self.assertEqual(wb.classify(drv(buildCommand=text))[0], "script", text)

    def test_wheel_is_unpacked(self):
        self.assertEqual(wb.classify(drv(src="/x/p-1.0-py3-none-any.whl"))[0], "unpacking")

    def test_a_phase_with_one_tool_is_a_build(self):
        self.assertFalse(wb.only_moves("mkdir $out\ngo build ./...\ncp x $out"))


class Selection(unittest.TestCase):
    def times(self, *seconds, before=0):
        runs = [[1000 * n, 1000 * s, before] for n, s in enumerate(seconds, 1)]
        return wb.last_times({"x86_64-linux planted-0.9": runs})

    def test_last_run_of_another_version_is_the_time(self):
        rows, _ = wb.select({"d": drv(buildPhase="compile")}, self.times(300, 120))
        self.assertEqual((rows[0][2].seconds, rows[0][2].exact), (120, True))

    def test_a_run_that_may_have_waited_is_a_bound_and_the_smallest_counts(self):
        rows, _ = wb.select({"d": drv(buildPhase="compile")}, self.times(300, 120, 2000, before=1))
        self.assertEqual((rows[0][2].seconds, rows[0][2].exact), (120, False))
        self.assertIn(" <=2m00s ", wb.table(rows, {"d": drv()}, {}))

    def test_a_package_run_without_phases_is_no_build(self):
        rows, _ = wb.select({"d": drv(buildPhase="compile")}, self.times(6, before=-1))
        self.assertIsNone(rows[0][2])

    def test_a_script_is_listed_when_its_shortest_run_is_long(self):
        script = {"d": drv(buildCommand="test")}
        self.assertEqual(len(wb.select(script, self.times(70, 65, 90, before=-1))[0]), 1)
        cargo = {"d": drv(buildCommand="cargo build")}
        self.assertEqual(len(wb.select(cargo, {})[0]), 1)
        rows, rest = wb.select(cargo, self.times(6, before=-1))
        self.assertEqual((rows, rest), ([], {"quick": 1}))
        self.assertTrue(wb.last_line(rows, rest).startswith("0 listed, 1 not listed (1 builds under a minute);"))
        for seconds in ((70, 5, 90), (400, 400)):
            rows, rest = wb.select(script, self.times(*seconds, before=-1))
            self.assertEqual((rows, rest["script"]), ([], 1))

    def test_an_unclear_tool_is_left_out_only_when_known_to_be_quick(self):
        self.assertEqual(len(wb.select({"d": drv()}, {})[0]), 1)
        self.assertEqual(wb.select({"d": drv()}, self.times(3)), ([], {"quick": 1}))

    def test_longest_first_and_unknown_last(self):
        drvs = {"a": drv("other-1", buildPhase="compile"), "b": drv(buildPhase="compile")}
        rows, rest = wb.select(drvs, self.times(3600))
        self.assertEqual([r[0] for r in rows], ["b", "a"])
        self.assertEqual(wb.last_line(rows, rest), "2 listed, 0 not listed; the 1 known times add up to at most 1h00m")


class Reading(unittest.TestCase):
    def test_only_builds_are_taken_from_the_dry_run(self):
        text = f"warning: x\nthese 2 derivations will be built:\n  {path('a')}\n  {path('b')}\nthis path will be fetched (1 MiB):\n  /nix/store/c\n"
        self.assertEqual(wb.to_build(text), [path("a"), path("b")])

    def test_names_without_versions(self):
        for name, key in {
            "python3.14-mcp-1.29.0": "python3-mcp",
            "linux-6.18.71-modules-shrunk": "linux-modules-shrunk",
            "catppuccin-bat-0-unstable-2025-06-29": "catppuccin-bat",
        }.items():
            self.assertEqual(wb.name_key(name), key)

    def test_the_difference_is_followed_to_the_missing_input(self):
        ours = {path("p"): drv(inputs=[path("dep"), path("a-tool")]), path("dep"): drv(), path("a-tool"): drv()}
        plain = {path("p", "1"): drv(inputs=[path("dep", "1"), path("a-tool", "1")]), path("dep", "1"): drv(), path("a-tool", "1"): drv()}
        chain = wb.differences(path("p"), path("p", "1"), {**ours, **plain}.get, {path("dep"): None})
        self.assertEqual(chain, [path("p"), path("dep")])


PAGE = """<tbody>    <tr>        <td>      <img src="x.svg" title="{0}" alt="{0}" class="build-status" />        </td>
<td><a class="row-link" href="https://hydra.nixos.org/build/7">7</a></td>
<td><time datetime="d" data-timestamp="1798128835" title="t">3d ago</time></td></tr>    <tr></tr></tbody>"""


class Hydra(unittest.TestCase):
    def reason(self, status, drvpath="ours", now=1798200000):
        def get(url, accept=""):
            return json.dumps({"drvpath": drvpath}) if "/build/" in url else PAGE.format(status)

        return wb.hydra_reason("p", "x86_64-linux", "ours", get, now)

    def test_reasons(self):
        self.assertEqual(self.reason("Failed"), "failed at Hydra 2026-12-24, build 7")
        self.assertTrue(self.reason("Failed", "older").startswith("not built at Hydra yet; failed there"))
        self.assertEqual(self.reason("Succeeded", "older"), "not built at Hydra yet, last good 2026-12-24")
        self.assertIn("not built at Hydra any more", self.reason("Succeeded", now=1898200000))

    def test_no_job_and_no_network(self):
        def fail(error):
            def get(*_):
                raise error

            return wb.hydra_reason("p", "x86_64-linux", "ours", get)

        self.assertEqual(fail(urllib.error.HTTPError("u", 404, "", {}, None)), "not built at Hydra at all")
        self.assertIn("not reached", fail(OSError("offline")))


if __name__ == "__main__":
    unittest.main()
