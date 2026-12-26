kind: junction
# fsdk-containers owns the one shared printing base (printing/base.bst): the
# patched FSDK CUPS, cups-filters, libcupsfilters, libppd, ghostscript,
# mutool, avahi-printing, PAPPL and pappl-retrofit. Reach FSDK only through
# fsdk-containers.bst:freedesktop-sdk.bst:... and add no patches or
# overrides here. The only option set is arch, which passes this project's
# target architecture through so the junction builds for the same arch; add
# no other options. See fsdk-containers docs/skills/printing-base.md.
sources:
  - kind: git_repo
    url: github:projectbluefin/fsdk-containers.git
    track: main
    ref: 5b32d09dbdaab75bc9c8fd65f710d31facb16893

  # The producer generates this gitignored include from its FSDK junction
  # before invoking bst; `just bst` and `just sbom` regenerate the same
  # gitignored file here via scripts/stage-fsdk-version.sh so junction
  # consumers stage the same value.
  - kind: local
    path: junction-files/fsdk-containers/include
    directory: include

config:
  options:
    arch: '%{arch}'
