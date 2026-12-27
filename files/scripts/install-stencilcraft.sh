#!/usr/bin/env bash
# Install the newest StencilCraft nightly release RPM from GitHub, checked
# against the release's SHA256SUMS.txt.
set -euo pipefail

readonly REPO="storytold/stencilcraft"
readonly RELEASES="https://github.com/${REPO}/releases"
readonly APP_ID="ai.storyteller.stencilcraft.nightly-v1"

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

# /releases/latest excludes prereleases. Only nightly tags are considered: stable
# releases share this feed but use a different package name, binaries and app ID.
# The Atom feed lists releases newest first and, unlike api.github.com, is not
# rate limited per runner IP (the API returned 403 from shared CI runners).
fetch -o "${TEMP_DIR}/releases.atom" "${RELEASES}.atom"
TAG=$(grep -oE "${RELEASES//./\\.}/tag/v[0-9.]+-nightly\.[A-Za-z0-9._-]*" "${TEMP_DIR}/releases.atom" | head -n 1 || true)
TAG=${TAG##*/}
[[ "${TAG}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+-nightly\.[A-Za-z0-9._-]+$ ]] || { echo "install-stencilcraft: could not find a nightly release tag in the Atom feed" >&2; exit 1; }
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
