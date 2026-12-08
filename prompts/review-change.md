# Review a change

Review the diff against `main` for this repository.

Check:

1. The change is the smallest complete fix for its stated problem.
2. Behaviour changes come with a test in `tests/`, and the test would fail without the change.
3. Image changes keep devel content out (see `verify-no-devel` in the `Justfile`).
4. Changes to the BuildStream graph, junction pin or `VERSION` still pass `just validate`.
5. Shell scripts use `set -euo pipefail` and quote variables.

Report each finding as `path:line: problem. fix.` Skip style nits that do not change meaning.
