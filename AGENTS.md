# AGENTS.md

PostScript Printer Application: a PAPPL based IPP printer application (C, `ps-printer-app.c`) that uses libcupsfilters, libppd and pappl-retrofit. It ships as an OCI image built with BuildStream on the freedesktop-sdk and fsdk-containers printing base. A snap recipe lives in `snap/`.

## Layout

- `ps-printer-app.c`, `Makefile`: application source and its build.
- `elements/`, `include/`, `junction-files/`, `project.conf`, `patches/`: BuildStream graph for the image (`oci/ps-printer-app.bst` is the target).
- `files/container-entrypoint.sh`, `scripts/`: container entrypoint and helper scripts.
- `rockcraft.yaml`, `snap/`: alternate packaging recipes.
- `tests/`: host-only checks and image verification scripts; see `tests/README.md`.
- `docs/`: CI, state and device isolation, and PPD benchmark notes.
- `VERSION`: release version, read by the Makefile and the publish workflow.

## Commands

Use the `Justfile`. BuildStream runs inside the pinned bst2 builder image through podman.

- `just validate`: host-only checks plus BuildStream graph resolution. Needs no image.
- `make test`: C and Python unit tests.
- `just build`: build the OCI image (runs `prepare-parent`, then `bst build`, then `export`).
- `just verify`: validate and verify a built image (run `just build` first). Individual steps are the `verify-*` recipes in the `Justfile`.

CI (`.github/workflows/fsdk-ci.yml`) runs `make test`, `just validate`, `just build` and `just verify` on x86_64 and AArch64. See `docs/fsdk-ci.md`.

## Conventions

- Use Conventional Commits and sign off commits (`git commit -s`).
- Target branch is `main`.
- Behaviour changes need a test in `tests/`. Keep shell tests host-only where possible.
- Do not edit `OWNERS`; it is generated from the org maintainers file.
- Changing the junction pin or `VERSION` affects publishing labels; run `tests/source-pins.sh` logic via `just validate`.
- Do not add devel content (headers, static libraries, pkg-config files) to the image.
- Review pull requests against the [review rubric](docs/review-rubric.md) before approving.
