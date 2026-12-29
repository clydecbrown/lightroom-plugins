#!/usr/bin/env python3
"""Tests for lrp.py, run against tools/testdata copied into a fresh temp folder per case. Run: python3 tools/test_lrp.py

Uses whatever Lua is installed. luac5.1 and luacheck are optional here (lrp.py warns without them outside CI), so these
tests set CI unset and check lrp.py's own logic: layout, versions, changelog sections, tags and reproducible zips.
"""

import hashlib
import io
import json
import os
import re
import shutil
import sys
import tempfile
import unittest
import zipfile
from contextlib import redirect_stderr, redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import lrp  # noqa: E402

TESTDATA = os.path.join(HERE, "testdata")
LUACHECKRC = os.path.join(os.path.dirname(HERE), ".luacheckrc")


class Repo(unittest.TestCase):
    def setUp(self):
        os.environ.pop("CI", None)
        os.environ.pop("GITHUB_OUTPUT", None)
        self.tmp = tempfile.mkdtemp(prefix="lrp-test.")
        self.addCleanup(shutil.rmtree, self.tmp)
        self.root = os.path.join(self.tmp, "repo")
        shutil.copytree(TESTDATA, self.root)
        shutil.copy(LUACHECKRC, self.root)
        self.p = os.path.join(self.root, "plugins", "sample")

    def lrp(self, *args):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), redirect_stderr(err):
            code = lrp.main(["--root", self.root, *args])
        return code, out.getvalue(), err.getvalue()

    def edit(self, rel, old, new):
        path = os.path.join(self.p, rel)
        with open(path, encoding="utf-8") as f:
            text = f.read()
        self.assertIn(old, text, f"fixture {rel} changed; update the test")
        with open(path, "w", encoding="utf-8") as f:
            f.write(text.replace(old, new))

    # --- happy paths

    def test_plugins_lists_folders(self):
        code, out, _ = self.lrp("plugins")
        self.assertEqual((code, json.loads(out)), (0, ["sample"]))

    def test_check_passes_and_runs_lua_tests(self):
        code, out, err = self.lrp("check")
        self.assertEqual(code, 0, err)
        self.assertIn("ok   greets by trimmed name", out)
        self.assertIn("1 test file(s)", out)

    def test_release_builds_zip_sha_and_notes(self):
        out_dir = os.path.join(self.tmp, "dist")
        gh_out = os.path.join(self.tmp, "gh_output")
        os.environ["GITHUB_OUTPUT"] = gh_out
        with open(os.path.join(self.root, "LICENSE"), "w") as f:
            f.write("the repository licence\n")
        code, _, err = self.lrp("release", "sample-v0.2.1", "--out", out_dir)
        self.assertEqual(code, 0, err)
        zpath = os.path.join(out_dir, "sample-0.2.1.zip")
        with zipfile.ZipFile(zpath) as z:
            # the plug-in's files, then the licence and the readme, which travel with it
            self.assertEqual(z.namelist(), ["sample.lrplugin/Greeting.lua", "sample.lrplugin/Info.lua",
                                            "sample.lrplugin/LICENSE", "sample.lrplugin/README.md"])
            self.assertEqual(z.read("sample.lrplugin/LICENSE"), b"the repository licence\n")
        with open(zpath, "rb") as f:
            digest = hashlib.sha256(f.read()).hexdigest()
        with open(zpath + ".sha256") as f:
            self.assertEqual(f.read(), f"{digest}  sample-0.2.1.zip\n")
        with open(os.path.join(out_dir, "notes.md")) as f:
            notes = f.read()
        self.assertIn("Greets people whose names start with a space.", notes)
        self.assertNotIn("First release", notes)
        self.assertNotIn("example.invalid", notes)
        with open(gh_out) as f:
            self.assertEqual(f.read(), "file=sample-0.2.1.zip\ntitle=ccb Sample 0.2.1\n")

    def test_zip_is_reproducible_and_skips_dotfiles(self):
        a = os.path.join(self.tmp, "a")
        self.assertEqual(self.lrp("plugin", "sample", "--out", a)[0], 0)
        src = os.path.join(self.p, "sample.lrdevplugin")
        open(os.path.join(src, ".DS_Store"), "w").close()
        os.utime(os.path.join(src, "Info.lua"), (1, 1))
        b = os.path.join(self.tmp, "b")
        self.assertEqual(self.lrp("plugin", "sample", "--out", b)[0], 0)
        with open(os.path.join(a, "sample-0.2.1.zip"), "rb") as fa, open(os.path.join(b, "sample-0.2.1.zip"), "rb") as fb:
            self.assertEqual(fa.read(), fb.read())

    # --- refusals

    def assertFails(self, args, pattern):
        code, _, err = self.lrp(*args)
        self.assertEqual(code, 1, err)
        self.assertRegex(err, pattern)

    def test_tag_version_mismatch(self):
        self.assertFails(["release", "sample-v0.3.0"], r"VERSION is 0\.2\.1, not 0\.3\.0")

    def test_missing_changelog_section(self):
        self.edit("sample.lrdevplugin/Info.lua", 'revision = 1, display = "0.2.1"', 'revision = 2, display = "0.2.2"')
        self.assertFails(["release", "sample-v0.2.2"], r"no `## \[0\.2\.2\] - YYYY-MM-DD` section")

    def test_undated_changelog_section(self):
        self.edit("CHANGELOG.md", "## [0.2.1] - 2026-12-10", "## [0.2.1]")
        self.assertFails(["release", "sample-v0.2.1"], r"has no date")

    def test_empty_changelog_section(self):
        self.edit("CHANGELOG.md", "### Fixed\n\n- Greets people whose names start with a space.\n", "")
        self.assertFails(["release", "sample-v0.2.1"], r"is empty")

    def test_bad_tag(self):
        self.assertFails(["release", "sample-0.2.1"], r"isn't <plug-in>-v")
        self.assertFails(["release", "Sample-v0.2.1"], r"isn't <plug-in>-v")

    def test_unknown_plugin(self):
        self.assertFails(["release", "other-v0.2.1"], r"no plug-in `other`")

    def test_display_name_prefix(self):
        self.edit("sample.lrdevplugin/Info.lua", "=ccb Sample", "=Sample")
        self.assertFails(["check"], r"LrPluginName must start with `ccb `")

    def test_version_has_three_numbers_shown_as_such(self):
        # LrC shows major.minor.revision.build and drops zeros at the end, so 0.1.0 would read "0.1" without `display`
        self.edit("sample.lrdevplugin/Info.lua", 'display = "0.2.1"', 'display = "0.2"')
        self.assertFails(["check"], r"display = \"0\.2\.1\"")

    def test_version_has_no_build_number(self):
        self.edit("sample.lrdevplugin/Info.lua", 'display = "0.2.1"', 'display = "0.2.1", build = 7')
        self.assertFails(["check"], r"no `build`")

    def test_non_numeric_version(self):
        self.edit("sample.lrdevplugin/Info.lua", "minor = 2", 'minor = "2b"')
        self.assertFails(["check"], r"whole numbers")

    def test_readme_needs_what_it_changes(self):
        self.edit("README.md", "## What the plug-in changes", "## Notes")
        self.assertFails(["check"], r"What the plug-in changes")

    def test_info_lua_error(self):
        self.edit("sample.lrdevplugin/Info.lua", "return {", "return {{")
        self.assertFails(["check"], r"Info\.lua")

    def test_failing_lua_test(self):
        self.edit("tests/greeting_test.lua", '"Hello, Ann!"', '"Hi, Ann!"')
        self.assertFails(["check"], r"greeting_test\.lua failed")

    def test_photo_in_plugin(self):
        open(os.path.join(self.p, "sample.lrdevplugin", "x.jpg"), "w").close()
        self.assertFails(["check"], r"no photos or catalogs")

    def test_duplicate_identifier(self):
        shutil.copytree(self.p, os.path.join(self.root, "plugins", "twin"))
        twin = os.path.join(self.root, "plugins", "twin")
        os.rename(os.path.join(twin, "sample.lrdevplugin"), os.path.join(twin, "twin.lrdevplugin"))
        self.assertFails(["check"], r"share LrToolkitIdentifier")

    def test_lua51_syntax_gate(self):
        if not lrp.find_tool("LUAC51", "luac5.1"):
            self.skipTest("no luac5.1 here (CI has it)")
        with open(os.path.join(self.p, "sample.lrdevplugin", "Half.lua"), "w") as f:
            f.write("return { half = function(n) return n // 2 end }\n")  # Lua 5.3+: LrC can't load it
        self.assertFails(["check"], r"syntax \(Lua 5\.1\)")

    def test_luacheck_flags_lua52_library_calls(self):
        if not lrp.find_tool("LUACHECK", "luacheck"):
            self.skipTest("no luacheck here (CI has it)")
        with open(os.path.join(self.p, "sample.lrdevplugin", "Spread.lua"), "w") as f:
            f.write("return { spread = function(t) return table.unpack(t) end }\n")  # 5.1 has unpack, not table.unpack
        self.assertFails(["check"], r"luacheck:[\s\S]*Spread\.lua.*unpack")

    def test_missing_tool_warns_locally_and_fails_in_ci(self):
        err = io.StringIO()
        with redirect_stderr(err):
            lrp.missing("luacheck", "hint")
        self.assertIn("warning: luacheck not found", err.getvalue())
        os.environ["CI"] = "true"
        try:
            with self.assertRaisesRegex(lrp.Fail, "luacheck not found"):
                lrp.missing("luacheck", "hint")
        finally:
            os.environ.pop("CI", None)

    def test_tool_env_must_exist(self):
        os.environ["LUAC51"] = os.path.join(self.tmp, "no-such-luac")
        try:
            with self.assertRaisesRegex(lrp.Fail, "LUAC51"):
                lrp.find_tool("LUAC51", "luac5.1")
        finally:
            os.environ.pop("LUAC51", None)

class ReleaseNotes(unittest.TestCase):
    def test_wrapped_list_items_become_one_line(self):
        body = ("- First item that is\n  wrapped over\n  three lines.\n"
                "- Second item.\n"
                "  - nested item that\n    wraps too.\n"
                "1. Numbered that\n   wraps.\n"
                "\nA paragraph that\nstays as written.\n"
                "\n```\n- code\n  stays\n```")
        self.assertEqual(lrp.unwrap_list_items(body),
                         "- First item that is wrapped over three lines.\n"
                         "- Second item.\n"
                         "  - nested item that wraps too.\n"
                         "1. Numbered that wraps.\n"
                         "\nA paragraph that\nstays as written.\n"
                         "\n```\n- code\n  stays\n```")


if __name__ == "__main__":
    unittest.main(verbosity=1)
