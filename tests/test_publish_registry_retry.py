#!/usr/bin/env python3
"""Retry the registry push only while GHCR does not know a new upload yet."""

import os
import re
import subprocess
import tempfile
import textwrap
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/registry-actions.yml"

# Fails with $MESSAGE for the first $FAILURES calls, then succeeds.
SKOPEO = """#!/usr/bin/env bash
echo call >> "$DIR/calls"
if [[ "$(wc -l < "$DIR/calls")" -le "$FAILURES" ]]; then
  echo "$MESSAGE" >&2
  exit 1
fi
echo ok
"""


def publish_script():
    """Return the run block of the step that pushes the images."""
    step = WORKFLOW.read_text().split("      - name: Publish architecture manifests and ", 1)[1]
    block = re.search(r"^        run: \|\n((?:(?:          .*)?\n)*)", step, re.M)
    return textwrap.dedent(block[1])


class RegistryRetryTests(unittest.TestCase):
    def run_helper(self, name, failures, message):
        script = publish_script()
        self.assertIn(f"{name}() {{", script)
        helper = script[script.index(f"{name}() {{"):]
        helper = helper[:helper.index("\n}\n") + 3]
        with tempfile.TemporaryDirectory() as directory:
            tmp = Path(directory)
            stub = tmp / "skopeo"
            stub.write_text(SKOPEO)
            stub.chmod(0o755)
            result = subprocess.run(
                ["bash", "-c", "set -euo pipefail\nsleep() { :; }\nauthfile=auth.json\n"
                 f"{helper}\n{name} docker://example"],
                env={**os.environ, "PATH": f"{tmp}:{os.environ['PATH']}", "DIR": str(tmp),
                     "FAILURES": str(failures), "MESSAGE": message},
                capture_output=True, text=True, check=False)
            return result, len((tmp / "calls").read_text().splitlines())

    def check_helper(self, name, retried):
        result, calls = self.run_helper(name, 2, retried)
        self.assertEqual((result.returncode, calls), (0, 3), result.stderr)
        self.assertEqual(result.stdout, "ok\n")
        result, calls = self.run_helper(name, 99, retried)
        self.assertEqual((result.returncode, calls), (1, 4))
        self.assertIn(retried, result.stderr)
        result, calls = self.run_helper(name, 99, "unauthorized: authentication required")
        self.assertEqual((result.returncode, calls), (1, 1))

    def test_push_retries_only_blob_unknown(self):
        self.check_helper("push_image", "uploading manifest: blob unknown to registry")

    def test_the_publish_step_uses_the_helper(self):
        after_helpers = publish_script().split("sources=()", 1)[1]
        self.assertEqual(after_helpers.count("push_image "), 1)
        self.assertNotIn("skopeo copy", after_helpers)


if __name__ == "__main__":
    unittest.main()
