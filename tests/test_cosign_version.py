"""Each cosign installer step must select a release explicitly."""
from pathlib import Path
import unittest

import yaml


class CosignVersionTest(unittest.TestCase):
    def test_installer_versions(self):
        workflows = Path(__file__).resolve().parents[1] / ".github/workflows"
        found = False
        for path in sorted(workflows.glob("*.y*ml")):
            workflow = yaml.safe_load(path.read_text())
            for job, config in workflow["jobs"].items():
                for index, step in enumerate(config.get("steps", []), 1):
                    if not step.get("uses", "").lower().startswith("sigstore/cosign-installer@"):
                        continue
                    found = True
                    with self.subTest(workflow=path.name, job=job, step=index):
                        release = (step.get("with") or {}).get("cosign-release", "")
                        self.assertRegex(release, r"^v\d+\.\d+\.\d+$")
        self.assertTrue(found, "No cosign installer steps found")
