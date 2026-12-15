#!/usr/bin/env bash
# Install the newest Canon Control Center release the way its RPM spec does,
# along with its calibrated paper/foil profiles and desktop/icon cache refresh.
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

tags_out=$(retry_cmd git ls-remote --tags --refs "${REPO}" 'v*') || {
  echo "install-canon-cc: failed to query tags from ${REPO}" >&2
  exit 1
}
VERSION=$(printf '%s\n' "${tags_out}" | sed 's|.*refs/tags/||' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1 || true)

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
install -pm 0644 -t "${PROFILES_DIR}" "${profile_files[@]}"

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

# Rebuild the hicolor icon index and desktop MIME database because ostree
# flattens mtimes to the epoch, so stale caches are never detected automatically.
gtk-update-icon-cache -f -t /usr/share/icons/hicolor
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications
fi

echo "install-canon-cc: installed ${VERSION} with ${#profile_files[@]} profiles"
