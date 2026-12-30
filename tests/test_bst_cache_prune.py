#!/usr/bin/env python3
"""Run the prune step of bst-cache.yml against a fake gh.

GitHub removes caches on its own once a repository is over its size limit, so
a cache can be gone between being listed and being deleted. That must not fail
the refill job. Any other delete error still must.
"""
import os
from pathlib import Path
import re
import subprocess
import tempfile
import textwrap
import unittest

WORKFLOW = Path(__file__).resolve().parents[1] / ".github/workflows/bst-cache.yml"

# Lists two old caches; deleting id 1 fails with $DELETE_ERROR.
FAKE_GH = """#!/usr/bin/env bash
if [[ "$2" == list ]]; then
  printf '1\\n2\\n'
elif [[ "$3" == 1 ]]; then
  echo "$DELETE_ERROR" >&2
  exit 1
fi
"""


def prune_script():
    """Return the run block of the prune step."""
    step = WORKFLOW.read_text().split("- name: Prune older BuildStream caches\n")[1]
    step = step.split("\n      - name:")[0]
    return textwrap.dedent(re.search(r"^        run: \|\n(.*)", step, re.M | re.S)[1])


def run_prune(delete_error):
    """Run the real prune script the way Actions does, with a fake gh."""
    with tempfile.TemporaryDirectory() as tmp:
        gh = Path(tmp) / "gh"
        gh.write_text(FAKE_GH)
        gh.chmod(0o755)
        env = {
            "PATH": f"{tmp}{os.pathsep}{os.environ['PATH']}",
            "GITHUB_REF": "refs/heads/main",
            "ARCH": "x86_64",
            "PREFIX": "bst-v1-x86_64-",
            "KEEP": "bst-v1-x86_64-keep",
            "DELETE_ERROR": delete_error,
        }
        return subprocess.run(["bash", "-e", "-c", prune_script()],
                              env=env, capture_output=True, text=True)


class PruneTests(unittest.TestCase):
    def test_already_evicted_cache_does_not_fail_the_step(self):
        result = run_prune("X Could not find a cache matching 1 in owner/repo")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("Deleting cache 2", result.stdout)

    def test_other_delete_errors_still_fail_the_step(self):
        result = run_prune("HTTP 403: Resource not accessible by integration")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("HTTP 403", result.stdout + result.stderr)
        self.assertNotIn("Deleting cache 2", result.stdout)


if __name__ == "__main__":
    unittest.main()
