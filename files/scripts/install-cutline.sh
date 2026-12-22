#!/usr/bin/env bash
# Install the newest Cutline release RPM from GitHub, checked against the
# release's SHA256SUMS.
set -euo pipefail

readonly RELEASES="https://github.com/zoro11031/cutline/releases"

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

fetch() {
  local rc=0
  curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 "$@" || rc=$?
  # Retry once over IPv4 if a container route fails to connect (exit 7).
  if (( rc == 7 )); then
    echo "install-cutline: connect failed, retrying over IPv4" >&2
    curl -fsSL -4 --retry 2 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 "$@"
    return $?
  fi
  return "${rc}"
}

# The latest-release page redirects to .../releases/tag/vX.Y.Z.
latest_url=$(fetch -o /dev/null -w '%{url_effective}' "${RELEASES}/latest")
TAG=${latest_url##*/}
[[ "${TAG}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "install-cutline: unexpected latest release URL: ${latest_url}" >&2; exit 1; }
VER="${TAG#v}"

fetch -o "${TEMP_DIR}/SHA256SUMS" "${RELEASES}/download/${TAG}/SHA256SUMS"

# Match either x86_64 (v0.8.0+) or noarch (<=v0.7.x) RPMs in SHA256SUMS.
mapfile -t matched_rpms < <(awk -v ver="${VER}" '
  $1 ~ /^[0-9a-f]{64}$/ && ($2 == "cutline-" ver "-1.x86_64.rpm" || $2 == "cutline-" ver "-1.noarch.rpm") { print $2 }
' "${TEMP_DIR}/SHA256SUMS")
if (( ${#matched_rpms[@]} != 1 )); then
  echo "install-cutline: expected 1 RPM for ${TAG} in SHA256SUMS, found ${#matched_rpms[@]}: ${matched_rpms[*]}" >&2
  exit 1
fi
readonly RPM_NAME="${matched_rpms[0]}"

echo "install-cutline: installing ${RPM_NAME}"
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
