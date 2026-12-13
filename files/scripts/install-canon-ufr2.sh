#!/usr/bin/env bash
set -euo pipefail

readonly URL="https://gdlp01.c-wss.com/gds/0/0100009240/43/linux-UFRII-drv-v640-m17n-10.tar.gz"
readonly SHA256="d688958358ab9d5f86fa66a5477399c448ebb6941820cdfd7368cbb6170337c2"
readonly RPM="linux-UFRII-drv-v640-m17n/x64/RPM/cnrdrvcups-ufr2-uk-6.40-1.10.x86_64.rpm"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

curl -fsSL --retry 3 -o "${TEMP_DIR}/drv.tar.gz" "${URL}"
echo "${SHA256}  ${TEMP_DIR}/drv.tar.gz" | sha256sum -c -
tar -xzf "${TEMP_DIR}/drv.tar.gz" -C "${TEMP_DIR}" "${RPM}"

# The RPM's %post restarts CUPS through init scripts that do not exist in a
# container build; ldconfig is the only part of it that matters here.
dnf install -y --setopt=tsflags=noscripts "${TEMP_DIR}/${RPM}"
dnf clean all
ldconfig

test -x /usr/lib/cups/filter/rastertoufr2

# Canon Control Center reads the US driver's PPD name; this package ships it as ZK.
ln -sf CNRCUPSMF750C2ZK.ppd /usr/share/cups/model/CNRCUPSMF750C2ZS.ppd
test -s /usr/share/cups/model/CNRCUPSMF750C2ZS.ppd
