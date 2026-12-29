# Pull request review rubric

Reviewers (people and agents) work through this list for every pull request to
`main`. Skip a section the change does not touch, but say which sections you
checked. A "no" on any item is a requested change unless the pull request
explains why the item does not apply.

CI is the verdict for builds and tests: `FSDK (x86_64)` and `FSDK (aarch64)` in
`.github/workflows/fsdk-ci.yml` run `make test`, `just validate`, `just build`
and `just verify` natively, and the merge queue gates every commit on them. Do
not approve a change whose claim depends on a check those jobs skip.

## 1. Scope and description

- [ ] The title follows Conventional Commits (`fix:`, `docs:`, `chore(deps):`,
      …) and the body says what changes for someone running the image.
- [ ] The pull request carries a `kind/*` label (Prow `/kind`) and links its
      issue with a closing keyword when it finishes one.
- [ ] Every commit has a `Signed-off-by` trailer matching its author. Dependency
      updates that Renovate commits as `mergeraptor[bot]` are exempt: a sign-off
      is a person's statement about their right to submit the work.
- [ ] The diff does only what the description says; unrelated cleanups are in
      their own pull request.

## 2. Patches in `patches/`

`patches/` is staging for the upstream Snap and Rock packaging only. The OCI
image takes every CUPS stack patch from fsdk-containers at the pinned ref
(`tests/fsdk-contract.sh`, "Build patches live in the shared seam").

- [ ] No file under `elements/` stages anything from `patches/`. A fix to CUPS,
      cups-filters, PAPPL or pappl-retrofit belongs in fsdk-containers'
      printing base, not here.
- [ ] Every file in `patches/` is still referenced by `rockcraft.yaml` or
      `snap/snapcraft.yaml`; a patch neither uses is deleted with its
      reference.
- [ ] A changed or added patch still applies to the source revision the Snap
      or Rock part pins (`git apply --check` against that revision), and the
      pull request says so.

## 3. PPD and driver lists

- [ ] A change to the Foomatic selection (`elements/printer-app/foomatic-ps-ppds.bst`),
      HPLIP (`elements/printer-app/hplip-ps.bst`, `hplip-hpps.bst`) or `generic-ps-printer.ppd`
      keeps PostScript-only PPDs: no PCL, PXL or PDF driver directories.
- [ ] `tests/payload-manifest.txt` names every driver, filter, backend and PPD
      archive the image must ship, each with its provenance; a moved or new
      payload path is updated there, not by loosening `tests/core-payload.sh`.
- [ ] `MIN_DRIVERS` in `tests/core-payload.sh` is not lowered to make a smaller
      driver list pass.
- [ ] When the PPD set or the foomatic-db snapshot changes, `SUPPORTED-PRINTERS.md`,
      its model counts and the README "Supported printers" summary match the
      new set, and `VERSION` moves with the foomatic-db snapshot date.
- [ ] Changes to driver matching or option mapping in `ps-printer-app.c` come
      with a case in `tests/test_ps_autoadd.c` (`make test`).

## 4. fsdk-containers pin

- [ ] `elements/fsdk-containers.bst` keeps `track: main` and a full 40-hex
      `ref:`. Renovate owns routine bumps; a hand-edited ref says why.
- [ ] The junction adds no patches or overrides, and no option besides the
      `arch: '%{arch}'` passthrough. There is still exactly one FSDK junction
      (`tests/fsdk-contract.sh`).
- [ ] `junction-files/fsdk-containers/include/fsdk-version.yml` is not
      committed: `scripts/stage-fsdk-version.sh` generates it from the pinned
      commit, and `tests/source-pins.sh` still reads the release
      (`just validate`).
- [ ] Every new BuildStream source has an immutable pin (commit or checksum).

## 5. OCI image build

- [ ] `elements/printer-app/core-runtime.bst` composes runtime domains only;
      no devel, debug, doc or static content reaches the image
      (`just verify-no-devel`, `just verify-slim`).
- [ ] The image still runs as `nonroot` (65532:65532) on the host network with
      all state under `/var/lib/ps-printer-app`; entrypoint changes keep the
      exit codes in the README (`64` malformed, `78` cannot be honoured) and
      `tests/entrypoint-*.sh` cover any new refusal.
- [ ] A new environment variable or server option is allow-listed, validated
      and documented in the README table.
- [ ] Image label, `VERSION` or publishing changes keep
      `registry-actions.yml` signing and verifying by digest before tagging,
      and do not touch the `PS_PUBLISH_APPROVED` gate (#198) without a
      maintainer.
- [ ] Workflow edits pass `actionlint .github/workflows/*.yml`, keep
      `permissions: {}` or `contents: read` defaults, pin third-party actions
      by commit SHA, and add no `pull_request_target` job that checks out pull
      request code.

## 6. Tests and evidence

- [ ] Behaviour changes come with a test that fails without the change, in the
      suite `just verify` or `make test` already runs. A new `tests/*.sh`
      script is wired into a `Justfile` recipe; an unwired test is dead.
- [ ] Tests check the built image or real output (IPP job state, bytes at
      `tests/socket-sink.py`), not repository source text or echoed input.
- [ ] Claims about printing stop at what the image can show: "job completed and
      PostScript reached the socket sink". Physical output and USB hardware are
      called out as unverified.

## 7. Documentation

- [ ] User-visible changes update the README, `docs/fsdk-ci.md`,
      `docs/state-and-device-isolation.md` or `tests/README.md` where the
      behaviour is described.
- [ ] Upstream Snap and Rock sections stay marked as upstream references, not
      as this fork's releases.
