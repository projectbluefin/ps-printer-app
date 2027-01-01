"""The Makefile installs the test page the application prints.

Host-only: the compiler, Ghostscript, cups-config and pkg-config are stubs.
"""

import os
import re
import shutil
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

# Writes whatever follows -o, so no compiler or libraries are needed.
STUB_CC = '''#!/bin/sh
while [ $# -gt 0 ]; do
  [ "$1" = -o ] && : > "$2"
  shift
done
'''
STUB_GS_OK = '''#!/bin/sh
for arg; do
  case $arg in -sOutputFile=*) echo %PDF-stub > "${arg#*=}" ;; esac
done
'''
STUB_GS_FAIL = STUB_GS_OK + "exit 1\n"
STUB_GS_EMPTY = "#!/bin/sh\nexit 0\n"


class MakefileTestPageTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        work = Path(tmp.name)
        self.src = work / "src"
        self.dest = work / "dest"
        self.bin = work / "bin"
        self.src.mkdir()
        self.bin.mkdir()
        for name in ("Makefile", "ps-printer-app.c", "ps-printer-app.1",
                     "ps-printer-app.service", "generic-ps-printer.ppd",
                     "testpage.ps"):
            shutil.copy(REPO / name, self.src)
        self.stub("cc", STUB_CC)
        self.stub("gs", STUB_GS_OK)
        self.stub("cups-config", "#!/bin/sh\n")
        self.stub("pkg-config", "#!/bin/sh\n")

    def stub(self, name, script):
        path = self.bin / name
        path.write_text(script)
        path.chmod(0o755)

    def make(self, *args):
        env = {k: v for k, v in os.environ.items()
               if k not in ("MAKEFLAGS", "MFLAGS", "DESTDIR")}
        env["PATH"] = f"{self.bin}{os.pathsep}{env['PATH']}"
        return subprocess.run(
            ["make", "-C", str(self.src), "CC=cc", "GS=gs", *args],
            capture_output=True, text=True, env=env)

    def install(self, *args):
        result = self.make("install", f"DESTDIR={self.dest}", "unitdir=", *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        return self.dest / "usr/share/ps-printer-app"

    def test_install_puts_testpage_where_the_app_looks(self):
        source = (REPO / "ps-printer-app.c").read_text()
        name = re.search(r'#define TESTPAGE "([^"]+)"', source).group(1)
        share = self.install()
        self.assertTrue((share / name).read_bytes().startswith(b"%PDF-"))
        self.assertEqual(stat.S_IMODE((share / name).stat().st_mode), 0o644)
        self.assertTrue((share / "testpage.ps").is_file())

    def test_clean_removes_the_generated_page(self):
        self.assertEqual(self.make("testpage.pdf").returncode, 0)
        self.assertEqual(self.make("clean").returncode, 0)
        self.assertFalse((self.src / "testpage.pdf").exists())
        self.assertTrue((self.src / "testpage.ps").is_file())

    def test_failed_ghostscript_leaves_no_partial_page(self):
        for script in (STUB_GS_FAIL, STUB_GS_EMPTY):
            with self.subTest(script=script):
                self.stub("gs", script)
                self.assertNotEqual(self.make("testpage.pdf").returncode, 0)
                self.assertEqual(list(self.src.glob("testpage.pdf*")), [])

    def test_packaged_build_needs_no_ghostscript_and_installs_no_pdf(self):
        self.stub("gs", "#!/bin/sh\nexit 1\n")
        result = self.make("TESTPAGE=")
        self.assertEqual(result.returncode, 0, result.stderr)
        share = self.install("TESTPAGE=")
        self.assertFalse((share / "testpage.pdf").exists())
        self.assertTrue((share / "testpage.ps").is_file())

    def test_packaging_recipes_skip_the_makefile_page(self):
        for recipe in ("elements/printer-app/application.bst",
                       "rockcraft.yaml", "snap/snapcraft.yaml"):
            with self.subTest(recipe=recipe):
                text = (REPO / recipe).read_text()
                part = text
                if recipe.endswith(".yaml"):
                    part = re.search(r"^  ps-printer-app:\n    plugin: make\n"
                                     r".*?(?=^  \S|\Z)", text, re.M | re.S).group(0)
                calls = [line for line in part.splitlines()
                         if re.match(r"\s*(- )?make ", line)
                         and not line.endswith("make clean")]
                self.assertEqual(len(calls), 2, calls)
                for call in calls:
                    self.assertIn(" TESTPAGE=", call)


if __name__ == "__main__":
    unittest.main()
