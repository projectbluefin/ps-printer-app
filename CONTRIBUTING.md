# Contributing to ps-printer-app

Thanks for helping. This repository builds the PostScript Printer Application as an OCI image with BuildStream on the freedesktop-sdk.

## Prerequisites

- `podman` (rootless works)
- [`just`](https://github.com/casey/just)
- `make`, a C compiler and `python3` with PyYAML for `make test`

BuildStream runs inside the pinned bst2 builder image through `just bst`. You do not install BuildStream yourself.

## Before you start

- Read [AGENTS.md](AGENTS.md). It describes the layout, the commands and the conventions.
- The [skills/](skills/) folder has short how-tos for common tasks, such as [building and verifying the image](skills/build-and-verify.md) and [adding a shell test](skills/add-shell-test.md).
- [tests/README.md](tests/README.md) explains what the image checks prove.

## Check your change

Run these from the repository root. CI runs the same commands on x86_64 and AArch64.

```
make test        # C and Python unit tests
just validate    # host-only checks and BuildStream graph resolution
just build       # build the OCI image
just verify      # check the built image (run just build first)
```

A change to docs, tests or CI only needs `make test` and `just validate`.

## Pull requests

- Target the `main` branch.
- Use [Conventional Commits](https://www.conventionalcommits.org/) for the PR title and commit messages, for example `fix: ...` or `docs: ...`.
- Sign off every commit (`git commit -s`).
- A behaviour change needs a test in `tests/`.
- Fill in the pull request template.

See [how issues and PRs work here](https://github.com/projectbluefin/common/blob/main/docs/skills/label-workflow.md) for how issues are triaged and how pull requests are reviewed and merged with Prow.

## Rules

- Do not edit `OWNERS`. It is generated from the organization's maintainers file.
- Do not add devel content (headers, static libraries, pkg-config files) to the image.
- Changing the junction pin or `VERSION` affects the published image labels. `just validate` checks them.

## Security

Report security problems as described in [SECURITY.md](SECURITY.md), not in a public issue.

## Code of conduct

This project follows the [code of conduct](CODE_OF_CONDUCT.md).

## License

By contributing, you agree that your work is licensed under the [Apache-2.0 license](LICENSE).
