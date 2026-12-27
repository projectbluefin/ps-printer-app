#!/usr/bin/env bash
# Host-only wiring test for the release SBOM. The publish job must run only
# `just sbom`: a full source fetch adds up to an hour and the SBOM does not need
# it. buildstream-sbom takes no --config option, so the `sbom` recipe must mount
# ci/buildstream.conf as the container's BuildStream user config.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 - "$repo_root" <<'PY'
import re
import sys
from pathlib import Path

root = Path(sys.argv[1])

workflow = (root / ".github/workflows/registry-actions.yml").read_text()
job = re.search(r"(?m)^  publish:\n((?:    [^\n]*\n?|[ \t]*\n)*)", workflow)
assert job, "publish job not found in registry-actions.yml"
publish = "\n".join(
    line for line in job.group(1).splitlines() if not line.lstrip().startswith("#")
)
assert not re.search(r"\bjust\s+(?:fetch\b|bst\s+source\s+fetch\b)", publish), (
    "the publish job must not fetch sources"
)
assert re.search(
    r"- name: Generate BuildStream-native SPDX SBOM\n\s+run: just sbom[ \t]*(?:\n|$)",
    publish,
), "the publish SBOM step must run exactly `just sbom`"

justfile = (root / "Justfile").read_text()
recipe = re.search(r"(?m)^sbom\b[^\n]*:\n((?:[ \t]+[^\n]*\n|\n)*)", justfile)
assert recipe, "Justfile recipe 'sbom' not found"
mount = (
    '-v "{{ justfile_directory() }}/ci/buildstream.conf'
    ':/root/.config/buildstream.conf:ro"'
)
assert any(
    line.strip().startswith(mount) for line in recipe.group(1).splitlines()
), "the sbom recipe must mount ci/buildstream.conf as the BuildStream user config"

# The commit pins only buildstream-sbom itself. Without both flags pip downloads
# the newest helper packages from PyPI into the publish job.
install = re.search(r"(?m)^\s*pip install [^\n]*buildstream-sbom\.git@[0-9a-f]{40}[^\n]*$", recipe.group(1))
assert install, "the sbom recipe must install buildstream-sbom from a full commit"
assert {"--no-build-isolation", "--no-deps"} <= set(install.group(0).split()), (
    "the buildstream-sbom install needs --no-build-isolation and --no-deps"
)
PY

echo "OK: publish-sbom"
