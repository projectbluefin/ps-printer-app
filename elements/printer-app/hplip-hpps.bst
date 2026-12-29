kind: manual
description: Build the HPLIP hpps filter.

# From HP's own release, not the Debian tree hplip-ps.bst takes the PPDs from:
# Debian's newest tag is 3.26.4, whose hpps overflows a buffer on a long user
# name and passes quotes and line breaks in job text to the printer as commands.
# Go back to one Debian source once hplip-ps.bst is at 3.26.10 or later.
sources:
  - kind: tar
    url: sourceforge:hplip/hplip-3.26.10.tar.gz
    ref: 55ddf24e22d3050bbbfd95ffd797c20f83d6e962bb40157b3e07a35d9e5eec45

build-depends:
  - fsdk-containers.bst:printing/base.bst
  - fsdk-containers.bst:freedesktop-sdk.bst:public-stacks/buildsystem-autotools.bst

# Only hpps, as the Rockcraft hplip part does; the rest of HPLIP is not part of
# this application.
#
# hppsfilter.c keeps "not in the PPD" as -1 in plain char and compares it with
# -1 (GetPPDValues/WriteSecurePrinting). char is unsigned on AArch64, so there
# the PIN job's @PJL SET HOLD/HOLDKEY lines were silently dropped; build it
# with the signed char it assumes on every architecture.
config:
  build-commands:
    - |
      cd prnt/hpps
      touch config.h
      cc $CFLAGS -fsigned-char -I. -o hpps *.c $LDFLAGS -lcups
      rm config.h
  install-commands:
    # /usr/lib/ps-printer-app is the application's symlink to the CUPS
    # server binary directory, so the filter lands where the application
    # looks for it.
    - install -D -m 0755 prnt/hpps/hpps "%{install-root}/usr/lib/cups/filter/hpps"
