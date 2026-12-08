# Build and verify

1. Run `make test` for unit tests.
2. Run `just validate` for host-only checks and graph resolution.
3. Run `just build` to produce the OCI image, then `just verify` to check it.
4. For one area only, run the matching recipe, for example `just verify-core` or `just verify-pin`. List them with `just --list`.

CI runs the same steps; see `docs/fsdk-ci.md`.
