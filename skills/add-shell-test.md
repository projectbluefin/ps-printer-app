# Add a host-only shell test

1. Copy the structure of a nearby script in `tests/`, such as `tests/entrypoint-validation.sh`.
2. Use `set -euo pipefail`. Make the script executable.
3. Add it to the `validate` recipe in the `Justfile` so the pull request gate runs it.
4. Check that it fails when the behaviour it guards is broken.
