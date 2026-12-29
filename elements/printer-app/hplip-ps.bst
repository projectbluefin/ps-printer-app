kind: manual
description: Pack the HPLIP PostScript PPDs.

sources:
  - kind: git_repo
    url: salsa:printing-team/hplip.v2.git
    track: debian/*
    ref: debian/3.26.4+dfsg0-3-0-gf27f786d5f1060cce7c92e42488bd5e5d00ba135

build-depends:
  - printer-app/pyppd.bst
  - fsdk-containers.bst:printing/base.bst
  - fsdk-containers.bst:freedesktop-sdk.bst:public-stacks/buildsystem-autotools.bst
  - fsdk-containers.bst:freedesktop-sdk.bst:components/findutils.bst
  - fsdk-containers.bst:freedesktop-sdk.bst:components/perl.bst

# Only the PostScript PPDs; hplip-hpps.bst builds the filter they name.
config:
  build-commands:
    - |
      mkdir -p PPD
      cp -a prnt/ps/. PPD/
      find PPD -type f ! -name '*.ppd*' -delete
      find PPD -type f -exec chmod 0644 {} +
      find PPD -name '*.ppd' -exec perl -p -i -e 's/^\*CloseUI(\s+)/*CloseUI:\1/; s/\*1284DeviceId/*1284DeviceID/' {} +
      pyppd -v -o hplip-ps-ppds PPD
  install-commands:
    - install -D -m 0755 hplip-ps-ppds "%{install-root}/usr/share/ppd/hplip-ps-ppds"
