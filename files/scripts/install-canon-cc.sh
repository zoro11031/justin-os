#!/usr/bin/env bash
# Install the newest Canon Control Center release the way its RPM spec does,
# along with its calibrated paper/foil profiles and build-time smoke tests.
set -euo pipefail

readonly REPO="git@github.com:zoro11031/canon-printer-suite.git"
readonly KEY_FILE="/tmp/canon-suite-key"
readonly GITHUB_HOST_KEY="github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl"
readonly APP_ID="io.github.zoro11031.CanonControlCenter"
readonly SHARE_DIR="/usr/share/canon-cc"
readonly PROFILES_DIR="${SHARE_DIR}/profiles"

[[ -s "${KEY_FILE}" ]] || { echo "install-canon-cc: CANON_SUITE_DEPLOY_KEY is not set" >&2; exit 1; }

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

# Secrets lose their trailing newline, and OpenSSH will not load a key without one.
install -m600 /dev/null "${TEMP_DIR}/key"
{ cat "${KEY_FILE}"; echo; } > "${TEMP_DIR}/key"
echo "${GITHUB_HOST_KEY}" > "${TEMP_DIR}/known_hosts"
export GIT_SSH_COMMAND="ssh -i ${TEMP_DIR}/key -o IdentitiesOnly=yes -o UserKnownHostsFile=${TEMP_DIR}/known_hosts -o StrictHostKeyChecking=yes -o BatchMode=yes -o ConnectTimeout=15"

retry_cmd() {
  local attempt=1
  local max_attempts=3
  while true; do
    if "$@"; then
      return 0
    fi
    if (( attempt >= max_attempts )); then
      return 1
    fi
    echo "install-canon-cc: attempt ${attempt} failed; retrying in 5s..." >&2
    sleep 5
    ((attempt++))
  done
}

VERSION=""
for attempt in 1 2 3; do
  if tags_out=$(git ls-remote --tags --refs "${REPO}" 'v*'); then
    VERSION=$(printf '%s\n' "${tags_out}" | sed 's|.*refs/tags/||' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1 || true)
    break
  fi
  if (( attempt < 3 )); then
    echo "install-canon-cc: git ls-remote attempt ${attempt} failed; retrying in 5s..." >&2
    sleep 5
  else
    echo "install-canon-cc: failed to query tags from ${REPO}" >&2
    exit 1
  fi
done

[[ -n "${VERSION}" ]] || { echo "install-canon-cc: no semver release tags (vX.Y.Z) found" >&2; exit 1; }
echo "install-canon-cc: installing ${VERSION}"

retry_cmd git -c advice.detachedHead=false clone -q --depth 1 --branch "${VERSION}" "${REPO}" "${TEMP_DIR}/suite"
cd "${TEMP_DIR}/suite"

rm -rf "${SHARE_DIR}"
install -d "${SHARE_DIR}"
cp -r canon_cc "${SHARE_DIR}/"
find "${SHARE_DIR}" -name __pycache__ -prune -exec rm -rf {} +

# Install calibrated paper/foil profiles shipped by the suite
install -d "${PROFILES_DIR}"
shopt -s nullglob
profile_files=(profiles/*.json)
shopt -u nullglob
if (( ${#profile_files[@]} == 0 )); then
  echo "install-canon-cc: no profile JSON files found in profiles/" >&2
  exit 1
fi
for pf in "${profile_files[@]}"; do
  install -pm 0644 "${pf}" "${PROFILES_DIR}/$(basename "${pf}")"
done

install -Dpm 0755 filters/canon-cpca-wrapper /usr/lib/cups/filter/canon-cpca-wrapper
install -Dpm 0644 ppd/CNRCUPSMF750ZS_FULL.ppd /usr/share/cups/model/CNRCUPSMF750ZS_FULL.ppd
install -Dpm 0644 ppd/CNRCUPSMF750ZS_FULLBLEED.ppd /usr/share/cups/model/CNRCUPSMF750ZS_FULLBLEED.ppd

install -Dpm 0755 bin/canon-print /usr/bin/canon-print
install -Dpm 0755 bin/canon-cc /usr/bin/canon-cc

install -d /usr/share/applications
sed -f packaging/desktop-for-package.sed "share/${APP_ID}.desktop" > "/usr/share/applications/${APP_ID}.desktop"
chmod 0644 "/usr/share/applications/${APP_ID}.desktop"
install -Dpm 0644 "share/icons/${APP_ID}.svg" "/usr/share/icons/hicolor/scalable/apps/${APP_ID}.svg"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "/usr/share/applications/${APP_ID}.desktop"
fi

# Verify all external CLI tools required for full desktop parity
for bin in gs pdfinfo pdftoppm rsvg-convert snmpget avahi-browse lpadmin lpstat cupsfilter canon-cc canon-print; do
  if ! command -v "${bin}" >/dev/null 2>&1; then
    echo "install-canon-cc: missing required runtime tool '${bin}'" >&2
    exit 1
  fi
done

# End-to-end headless import, native CanoFine, Qt 6, image/CUPS bindings, and profile check
PYTHONPATH="${SHARE_DIR}" \
CANON_CC_PROFILE_PATH="${PROFILES_DIR}" \
QT_QPA_PLATFORM=offscreen \
python3 - <<'PY'
import ctypes
import cups
import numpy
import requests
from PIL import Image
from PySide6 import QtWidgets

import canon_cc.calibration
import canon_cc.canofine
import canon_cc.cli
import canon_cc.device
import canon_cc.images
import canon_cc.inject
import canon_cc.profiles
import canon_cc.raster_stage
import canon_cc.snmp
import canon_cc.testsheets

# Confirm Canon's native CanoFine shared library loads cleanly
ctypes.CDLL("libcaepcmufr2.so.1")

# Confirm shipped calibrated profiles are discovered via CANON_CC_PROFILE_PATH
loaded = canon_cc.profiles.all_profiles()
expected = {"300 gsm Cardstock", "310 gsm Cardstock", "330 gsm Cardstock", "300 gsm Foil"}
missing = expected - set(loaded)
if missing:
    raise SystemExit(f"missing shipped Canon profiles: {sorted(missing)}")

print(f"install-canon-cc: verified imports, Qt 6, Pillow, pycups, CanoFine, and {len(loaded)} profiles")
PY

find "${SHARE_DIR}" -name __pycache__ -prune -exec rm -rf {} +
