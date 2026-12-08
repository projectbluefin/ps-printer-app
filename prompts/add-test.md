# Add a test

Add a test for the behaviour change described below.

- Prefer a host-only test: a shell script in `tests/` listed in the `validate` recipe of the `Justfile`, or a Python `unittest` file `tests/test_*.py` wired into `make test`.
- Use image-based tests (`tests/core-*.sh` style, run through a `verify-*` recipe) only when the behaviour needs a running container.
- Read `tests/README.md` and a neighbouring test first, and follow its structure.
- Show that the test fails without the change.
