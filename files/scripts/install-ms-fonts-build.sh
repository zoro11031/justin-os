#!/usr/bin/env bash
# Install Microsoft Core Fonts during image build.
# Font cache and SELinux contexts are refreshed once after all font scripts run.
set -euo pipefail

readonly E_DOWNLOAD=1
readonly E_CHECKSUM=2
readonly E_INSTALL=3
readonly E_VERIFY=4

readonly RPM_URL="https://downloads.sourceforge.net/project/mscorefonts2/rpms/msttcore-fonts-installer-2.6-1.noarch.rpm"
readonly RPM_SHA256="55d7f3a86533225634ff3ea2384b4356d9665a29cc7eeacff16602a1714afbb4"
readonly FONT_DIR="/usr/share/fonts/msttcore"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

cd "${TEMP_DIR}"

echo "Downloading msttcore-fonts-installer..."
if ! curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 \
  -o msttcore-fonts-installer.rpm "${RPM_URL}"; then
  echo "ERROR: Failed to download msttcore-fonts-installer" >&2
  exit ${E_DOWNLOAD}
fi

echo "Verifying SHA256 checksum..."
if ! echo "${RPM_SHA256}  msttcore-fonts-installer.rpm" | sha256sum -c -; then
  echo "ERROR: Checksum mismatch for msttcore-fonts-installer.rpm" >&2
  exit ${E_CHECKSUM}
fi

echo "Installing msttcore-fonts-installer to ${FONT_DIR}..."
# --nodigest for Fedora 43+, --nosignature for 45+ (the upstream RPM is unsigned;
# integrity is verified above via pinned SHA256).
if ! rpm -ivh --nodigest --nosignature msttcore-fonts-installer.rpm; then
  echo "ERROR: Failed to install msttcore-fonts-installer" >&2
  exit ${E_INSTALL}
fi

# msttcore-fonts-installer downloads font archives inside %post and can exit 0
# even when SourceForge mirrors fail. Verify core fonts actually landed.
shopt -s nullglob
ttf_files=("${FONT_DIR}"/*.ttf "${FONT_DIR}"/*.TTF)
shopt -u nullglob
if (( ${#ttf_files[@]} < 20 )); then
  echo "ERROR: Expected >=20 TrueType fonts in ${FONT_DIR}, found ${#ttf_files[@]}" >&2
  exit ${E_VERIFY}
fi
for required_font in arial.ttf times.ttf cour.ttf; do
  if [[ ! -s "${FONT_DIR}/${required_font}" ]]; then
    echo "ERROR: Missing expected font ${FONT_DIR}/${required_font}" >&2
    exit ${E_VERIFY}
  fi
done

echo "Microsoft Core Fonts installed and verified (${#ttf_files[@]} fonts in ${FONT_DIR})"
