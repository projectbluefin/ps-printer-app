#!/usr/bin/env python3
"""Check how ci-alert.yml routes runs and run its cache refill step.

The step runs against a fake gh that records every issue command. A job that
hits its time limit can be reported as cancelled, so a cancelled run must alert
only when a job ran up to that limit.
"""
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import textwrap
import unittest

WORKFLOWS = Path(__file__).resolve().parents[1] / ".github/workflows"
ALERT = (WORKFLOWS / "ci-alert.yml").read_text()

# `gh api` applies the caller's own --jq filter to $JOBS; `gh issue view`
# prints $STATE; every other command is recorded in $LOG.
FAKE_GH = """#!/usr/bin/env bash
if [[ "$1" == api ]]; then
  jq -r "$4" <<< "$JOBS"
elif [[ "$2" == view ]]; then
  echo "$STATE"
else
  echo "$2 $3" >> "$LOG"
fi
"""


def job_block(name):
    """Return the text of one job."""
    block = re.split(rf"^  {name}:\n", ALERT, flags=re.M)[1]
    return re.split(r"^  [\w-]+:\n", block, flags=re.M)[0]


def refill_script():
    """Return the run block of the cache refill alert step."""
    step = job_block("cache-refill-alert").split(
        "- name: Open, update or close the alert issue\n")[1]
    return textwrap.dedent(re.search(r"^        run: \|\n(.*)", step, re.M | re.S)[1])


def run_refill(conclusion, existing="", state="", jobs=()):
    """Run the real step and return the issue commands it issued."""
    with tempfile.TemporaryDirectory() as tmp:
        gh = Path(tmp) / "gh"
        gh.write_text(FAKE_GH)
        gh.chmod(0o755)
        log = Path(tmp) / "log"
        log.touch()
        env = {
            "PATH": f"{tmp}{os.pathsep}{os.environ['PATH']}",
            "GH_REPO": "owner/repo",
            "CONCLUSION": conclusion,
            "RUN_ID": "1",
            "RUN_URL": "https://example.invalid/run/1",
            "EXISTING": existing,
            "STATE": state,
            "JOBS": json.dumps({"jobs": list(jobs)}),
            "LOG": str(log),
        }
        subprocess.run(["bash", "-e", "-c", refill_script()],
                       env=env, check=True, capture_output=True, text=True)
        return log.read_text().splitlines()


def cancelled_job(completed_at):
    return {"conclusion": "cancelled", "started_at": "2026-01-01T00:00:00Z",
            "completed_at": completed_at}


class RoutingTests(unittest.TestCase):
    def test_each_job_handles_only_its_own_watched_workflow(self):
        watched = json.loads(re.search(r"^    workflows: (\[.*\])$", ALERT, re.M)[1])
        for job, workflow, source in (
                ("alert", "Publish signed FSDK OCI image", "registry-actions.yml"),
                ("cache-refill-alert", "BuildStream cache refill", "bst-cache.yml")):
            with self.subTest(job=job):
                self.assertIn(workflow, watched)
                self.assertIn(f"workflow_run.name == '{workflow}' &&", job_block(job))
                # A renamed workflow would silently stop being watched.
                self.assertIn(f"name: {workflow}\n", (WORKFLOWS / source).read_text())


class RefillAlertTests(unittest.TestCase):
    def test_failures_open_an_issue(self):
        for conclusion in ("failure", "timed_out"):
            with self.subTest(conclusion=conclusion):
                self.assertEqual(run_refill(conclusion), ["create --title"])

    def test_repeat_failure_comments_on_the_open_issue(self):
        self.assertEqual(run_refill("failure", "7", "OPEN"), ["comment 7"])

    def test_new_failure_reopens_the_closed_issue(self):
        self.assertEqual(run_refill("failure", "7", "CLOSED"), ["reopen 7", "comment 7"])

    def test_success_closes_only_an_open_issue(self):
        self.assertEqual(run_refill("success", "7", "OPEN"), ["close 7"])
        self.assertEqual(run_refill("success", "7", "CLOSED"), [])
        self.assertEqual(run_refill("success"), [])

    def test_early_cancellation_is_ignored(self):
        never_started = {"conclusion": "cancelled", "started_at": None, "completed_at": None}
        jobs = [cancelled_job("2026-01-01T00:10:00Z"), never_started]
        self.assertEqual(run_refill("cancelled", jobs=jobs), [])

    def test_cancellation_at_the_time_limit_alerts(self):
        jobs = [cancelled_job("2026-01-01T06:00:05Z")]
        self.assertEqual(run_refill("cancelled", jobs=jobs), ["create --title"])


if __name__ == "__main__":
    unittest.main()
