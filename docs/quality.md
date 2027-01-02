# Quality dashboard

This page is the human dashboard for this repository's quality signals. Nothing
in CI or in an agent reads it: it maps each signal to the place you can look at
it, says whether it blocks anything, and gives the local command that produces
the same evidence. When this page and a workflow or test disagree, the workflow
and test win — update the page.

The checks fall into three layers: host-only unit and contract tests, a full
native image build plus appliance verification on two architectures, and the
signed release, which runs after each merge to `main`.

## Signals

| Signal | Live view | Gate | What it proves |
| --- | --- | --- | --- |
| Host unit tests (`make test`) | `FSDK image CI` → `FSDK (x86_64)` / `FSDK (aarch64)` → `Unit tests` step | Required: a step inside both required `FSDK` checks | The C code, the Renovate contract, the IPP client the appliance suites trust, the numeric version, and the two negative tests for the image guards behave as their tests say. Needs no image and no printer. |
| Host-only contract and entrypoint checks (`just validate`) | `FSDK image CI` → `just verify` → first `just validate` | Required: `just verify` is part of both `FSDK` checks | The FSDK contract holds against the resolved graph, the entrypoint refuses bad settings before touching state, the runtime-parent pin resolves, the pinned junction's FSDK release is labelable, the publish SBOM step fetches no sources, and the graph itself resolves. Builds no image. |
| Full native image build and `just verify` | `FSDK image CI` → `FSDK (x86_64)` / `FSDK (aarch64)`; jobs `FSDK` | Required for the merge queue | The image builds and exports on both architectures, carries no devel or forbidden slim content, runs as a user would, prints a real job over IPP to a socket sink, preserves state, and passes the PIN, instance-isolation and USB-quirk suites. |
| Publish and signing | `Publish signed FSDK OCI image` on every push to `main`; failure opens or reopens the `[CI] Publish signed FSDK OCI image failed on main` issue through `CI alert` | Gates what users pull; not a pull-request check | The merge-queue-verified commit is rebuilt on both architectures, signed keyless with cosign plus a signed SPDX SBOM, verified by digest, and only then tagged. A failed run leaves no tagged, unsigned image. |
| Foomatic PPD build benchmark | `Foomatic PPD build benchmark` → job summary (Markdown, plus raw JSON under a details block) | Advisory; does not block | The shipped PPD archive still builds from the pinned foomatic-db and pyppd commits, with per-phase timings, archive size, SHA-256 and driver count on amd64 and arm64. The 1,000-driver floor is its only size threshold. |
| Service advertisements (manual) | `just verify-service-advertisements` on a built image | None | Two named instances advertise their own `_ipps-system._tcp` name and `_ipp._tcp` queue on their own ports; Avahi's sample SSH/SFTP records stay absent before, during and after a restart. Requires a host Avahi daemon. |
| Bundled source versions | [Bundled sources behind upstream](../.github/workflows/sources-behind.yml), daily at 07:17 UTC on `main` or manually | Advisory | Compares the four bundled pins against Fedora or upstream releases, using OpenPrinting tags for pyppd. The run summary reports each source and the workflow maintains a tracking issue for outdated versions. |
| SPDX SBOM | `just sbom`, attached by the publish workflow | None on its own | The resolved `oci/ps-printer-app.bst` graph is captured as SPDX JSON for the release. |

`just verify` is the aggregate local gate. It runs `just validate`,
`verify-contract` (the negative tests for the contract check), `verify-no-devel`,
`verify-slim`, then the appliance and print-path suites, and finally
`check-no-remote-login-records`.

## Run the same checks locally

On native x86_64 or aarch64 with `git` and a C compiler:

```sh
make test
```

`make test` needs `python3` and `just` as well. It compiles the unit test against
the real `ps-printer-app.c` with PAPPL/CUPS stubs, then runs the repository's
host-only Python tests. It needs no image and no printer, and is the first thing
to run after changing C code, `VERSION`, `renovate.json`, the IPP client, or
either image guard. The benchmark helper tests run in the benchmark workflow,
not here.

For the graph and entrypoint contracts, with Podman, FUSE and `just`:

```sh
just validate
```

This resolves the BuildStream graph in the pinned `bst2` builder, so it needs the
network the first time. It builds no image.

For the full image and appliance evidence:

```sh
just build     # tags ghcr.io/projectbluefin/ps-printer-app:build
just verify
```

`just build` needs Podman, `fuse3`, `cosign` and `skopeo` on the host, and pulls
the signed runtime parent before building. The CI jobs allow six hours per
architecture; a local warm cache is faster but this is the expensive layer.
`just verify` needs the image built by the previous command (or `IMAGE=` set to
another image) and Podman.

The benchmark runs on its pinned checkouts, with `gzip`, `perl` and `xz-utils`:

```sh
python3 scripts/benchmark_foomatic_ppds.py \
  /path/to/foomatic-db /path/to/pyppd /tmp/foomatic-ppd.json
```

See [foomatic-ppd-benchmark.md](foomatic-ppd-benchmark.md) for the commits and
what each phase measures.

## How a merge is gated

A pull request to `main` runs `FSDK (x86_64)` and `FSDK (aarch64)`, each of which
runs `make test`, builds and exports the image, checks the shared runtime layer
digest, and runs `just verify`. The merge queue requires both. There is no
separate lint-only or unit-only check to fall back on, so a red `FSDK` check is
the whole gate.

On `main`, `Publish signed FSDK OCI image` rebuilds the image and runs
`just verify` again before publishing. `CI alert` watches it and
`BuildStream cache refill`, with one issue each. For publishing it creates or
reopens the issue for a failure and closes it once a successful run's SHA is the
current `main` HEAD, so an older green run cannot hide a newer failure. Skipped
jobs are not evidence — while `PS_PUBLISH_APPROVED` is unset, every publish job
is skipped and that is expected, not a pass.

## Failure and skip semantics

- A partial graph fails `Check FSDK integration prerequisites`; it does not skip
  the native jobs, so a skeleton repository cannot appear green by having nothing
  to build.
- The standalone `Validate BuildStream graph` step is conditioned out of the
  full-build job. `just verify` runs `just validate` again before the image
  suites, so the contract still gates the run.
- The benchmark is not a merge gate. A slow run is a comparison input; a failure
  means the pipeline helper tests failed, the archive could not be built, or it
  fell below the 1,000-driver floor.
- A publish failure is the only signal that opens an issue automatically. Other
  failures stay in the Actions run and the required check.

## Not covered

These limits are deliberate and should be recorded here until they change:

- **Printer hardware.** No paper output, USB enumeration, LAN DNS-SD discovery
  from another host, or authenticated PAM administration is verified. The
  appliance suites stop at PostScript bytes reaching a socket sink and at the
  refusal paths for settings the image cannot honour. See
  [state-and-device-isolation.md](state-and-device-isolation.md).
- **Publishing before merge.** Pull requests and the merge queue do not run
  `Publish signed FSDK OCI image`, so a publishing or signing fault shows up only
  on `main`.
- **No coverage percentage.** There is no line-coverage tool or threshold. The
  signals are behavioural: tests must fail when the invariant they guard breaks.
- **The benchmark is not a trend.** It records one run per architecture and does
  not compare against history, measure OCI image size, or include BuildStream
  sandbox overhead.
- **Scheduled source check only.** The daily bundled-source report checks
  versions. The build and appliance suites run through the Actions gates above.
  This page and the Actions run pages serve as the dashboard.

## Changing a signal

When adding or renaming a check:

1. Make it fail closed. A missing prerequisite must fail the job, never skip it.
2. Pair a guard with a negative test that breaks the invariant in a scratch copy
   and requires the guard to fail (`tests/fsdk-contract-test.sh` and
   `tests/test_verify_no_devel.py` are the pattern). A green check that can no
   longer reject anything is not evidence.
3. Add it to `just validate` or `just verify` if a contributor should be able to
   reproduce it, and update this page's `Signals` table.
