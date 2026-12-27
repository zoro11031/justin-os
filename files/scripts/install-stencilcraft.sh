#!/usr/bin/env bash
# Install the newest stable StencilCraft release RPM from GitHub, checked
# against the release's SHA256SUMS.txt.
set -euo pipefail

readonly REPO="storytold/stencilcraft"
readonly RELEASES="https://github.com/${REPO}/releases"
readonly APP_ID="ai.storyteller.stencilcraft"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

fetch() {
  local rc=0
  curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 "$@" || rc=$?
  # Retry once over IPv4 if a container route fails to connect (exit 7).
  if (( rc == 7 )); then
    echo "install-stencilcraft: connect failed, retrying over IPv4" >&2
    curl -fsSL -4 --retry 2 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 "$@"
    return $?
  fi
  return "${rc}"
}

# The latest-release page excludes prereleases (nightlies) and redirects to
# .../releases/tag/vX.Y.Z. Unlike api.github.com, it is not rate limited per
# runner IP (the API returned 403 from shared CI runners).
latest_url=$(fetch -o /dev/null -w '%{url_effective}' "${RELEASES}/latest")
TAG=${latest_url##*/}
[[ "${TAG}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "install-stencilcraft: unexpected latest release URL: ${latest_url}" >&2; exit 1; }
readonly RPM_NAME="stencilcraft-${TAG#v}-linux-x86_64.rpm"

echo "install-stencilcraft: installing ${RPM_NAME}"
fetch -o "${TEMP_DIR}/SHA256SUMS.txt" "${RELEASES}/download/${TAG}/SHA256SUMS.txt"
fetch -o "${TEMP_DIR}/${RPM_NAME}" "${RELEASES}/download/${TAG}/${RPM_NAME}"

# SHA256SUMS.txt uses CRLF line endings.
tr -d '\r' < "${TEMP_DIR}/SHA256SUMS.txt" > "${TEMP_DIR}/SHA256SUMS.lf"
(cd "${TEMP_DIR}" && grep -E "^[0-9a-f]{64}  ${RPM_NAME//./\\.}\$" SHA256SUMS.lf | sha256sum -c -)

# The RPM is signed with an upstream OpenPGP key not bundled in Fedora; integrity
# is checked above against SHA256SUMS.txt.
dnf -y install --nogpgcheck "${TEMP_DIR}/${RPM_NAME}"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "/usr/share/applications/${APP_ID}.desktop"
fi

# ostree flattens mtimes to the epoch, so rebuild the icon and desktop caches.
gtk-update-icon-cache -f -t /usr/share/icons/hicolor
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications
fi

echo "install-stencilcraft: installed ${RPM_NAME}"
