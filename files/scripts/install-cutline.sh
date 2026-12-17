#!/usr/bin/env bash
# Install the newest Cutline release RPM from GitHub, checked against the
# release's SHA256SUMS.
set -euo pipefail

readonly RELEASES="https://github.com/zoro11031/cutline/releases"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

fetch() {
  curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 "$@"
}

# The latest-release page redirects to .../releases/tag/vX.Y.Z.
latest_url=$(fetch -o /dev/null -w '%{url_effective}' "${RELEASES}/latest")
TAG=${latest_url##*/}
[[ "${TAG}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "install-cutline: unexpected latest release URL: ${latest_url}" >&2; exit 1; }
readonly RPM_NAME="cutline-${TAG#v}-1.noarch.rpm"

echo "install-cutline: installing ${RPM_NAME}"
fetch -o "${TEMP_DIR}/SHA256SUMS" "${RELEASES}/download/${TAG}/SHA256SUMS"
fetch -o "${TEMP_DIR}/${RPM_NAME}" "${RELEASES}/download/${TAG}/${RPM_NAME}"
(cd "${TEMP_DIR}" && grep -E "^[0-9a-f]{64}  ${RPM_NAME//./\\.}\$" SHA256SUMS | sha256sum -c -)

# dnf resolves the RPM's dependencies from the Fedora repositories.
dnf -y install "${TEMP_DIR}/${RPM_NAME}"

# ostree flattens mtimes to the epoch, so rebuild the icon and desktop caches.
gtk-update-icon-cache -f -t /usr/share/icons/hicolor
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications
fi

echo "install-cutline: installed ${RPM_NAME}"
