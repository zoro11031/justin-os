#!/usr/bin/env bash
# Install the newest Canon Control Center release the way its RPM spec does.
set -euo pipefail

readonly REPO="git@github.com:zoro11031/canon-printer-suite.git"
readonly KEY_FILE="/tmp/canon-suite-key"
readonly GITHUB_HOST_KEY="github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl"
readonly APP_ID="io.github.zoro11031.CanonControlCenter"
readonly SHARE_DIR="/usr/share/canon-cc"

[[ -s "${KEY_FILE}" ]] || { echo "install-canon-cc: CANON_SUITE_DEPLOY_KEY is not set" >&2; exit 1; }

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

# Secrets lose their trailing newline, and OpenSSH will not load a key without one.
install -m600 /dev/null "${TEMP_DIR}/key"
{ cat "${KEY_FILE}"; echo; } > "${TEMP_DIR}/key"
echo "${GITHUB_HOST_KEY}" > "${TEMP_DIR}/known_hosts"
export GIT_SSH_COMMAND="ssh -i ${TEMP_DIR}/key -o IdentitiesOnly=yes -o UserKnownHostsFile=${TEMP_DIR}/known_hosts"

VERSION=$(git ls-remote --tags --refs "${REPO}" 'v*' | sed 's|.*refs/tags/||' | sort -V | tail -n1)
[[ -n "${VERSION}" ]] || { echo "install-canon-cc: no release tags found" >&2; exit 1; }
echo "install-canon-cc: installing ${VERSION}"

git -c advice.detachedHead=false clone -q --depth 1 --branch "${VERSION}" "${REPO}" "${TEMP_DIR}/suite"
cd "${TEMP_DIR}/suite"

rm -rf "${SHARE_DIR}"
install -d "${SHARE_DIR}"
cp -r canon_cc "${SHARE_DIR}/"
find "${SHARE_DIR}" -name __pycache__ -prune -exec rm -rf {} +

install -Dpm 0755 filters/canon-cpca-wrapper /usr/lib/cups/filter/canon-cpca-wrapper
install -Dpm 0644 ppd/CNRCUPSMF750ZS_FULL.ppd /usr/share/cups/model/CNRCUPSMF750ZS_FULL.ppd
install -Dpm 0644 ppd/CNRCUPSMF750ZS_FULLBLEED.ppd /usr/share/cups/model/CNRCUPSMF750ZS_FULLBLEED.ppd

install -Dpm 0755 bin/canon-print /usr/bin/canon-print
install -Dpm 0755 bin/canon-cc /usr/bin/canon-cc

install -d /usr/share/applications
sed -f packaging/desktop-for-package.sed "share/${APP_ID}.desktop" > "/usr/share/applications/${APP_ID}.desktop"
install -Dpm 0644 "share/icons/${APP_ID}.svg" "/usr/share/icons/hicolor/scalable/apps/${APP_ID}.svg"

PYTHONPATH="${SHARE_DIR}" python3 -c "import canon_cc.inject, canon_cc.raster_stage, canon_cc.cli"
find "${SHARE_DIR}" -name __pycache__ -prune -exec rm -rf {} +
