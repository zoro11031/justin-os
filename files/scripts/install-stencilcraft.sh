#!/usr/bin/env bash
# Install the newest StencilCraft nightly release RPM from GitHub, checked
# against both the GitHub API asset digest and SHA256SUMS.txt.
set -euo pipefail

readonly REPO="storytold/stencilcraft"
readonly API="https://api.github.com/repos/${REPO}"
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

# /releases/latest excludes prereleases, and StencilCraft currently ships nightly prereleases only.
fetch -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" \
  -o "${TEMP_DIR}/releases.json" "${API}/releases?per_page=10"

# Prints: tag, rpm filename, sha256 digest from the newest non-draft release with an x86_64 RPM.
read -r TAG RPM_NAME API_SHA256 < <(python3 -I - "${TEMP_DIR}/releases.json" <<'PY'
import json, re, sys
releases = json.load(open(sys.argv[1]))
pattern = re.compile(r"^stencilcraft-.+-linux-x86_64\.rpm$")
for rel in releases:
    if rel.get("draft"):
        continue
    assets = [a for a in rel.get("assets", []) if pattern.fullmatch(a.get("name", ""))]
    if len(assets) == 1:
        asset = assets[0]
        digest = asset.get("digest") or ""
        if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
            sys.exit(f"install-stencilcraft: {asset['name']} has no sha256 digest")
        print(rel["tag_name"], asset["name"], digest.removeprefix("sha256:"))
        break
else:
    sys.exit("install-stencilcraft: no recent release contains a single linux-x86_64 RPM")
PY
)

echo "install-stencilcraft: installing ${RPM_NAME} from ${TAG}"
fetch -o "${TEMP_DIR}/SHA256SUMS.txt" "${RELEASES}/download/${TAG}/SHA256SUMS.txt"
fetch -o "${TEMP_DIR}/${RPM_NAME}" "${RELEASES}/download/${TAG}/${RPM_NAME}"

# SHA256SUMS.txt uses CRLF line endings.
tr -d '\r' < "${TEMP_DIR}/SHA256SUMS.txt" > "${TEMP_DIR}/SHA256SUMS.lf"
(cd "${TEMP_DIR}" && grep -E "^[0-9a-f]{64}  ${RPM_NAME//./\\.}\$" SHA256SUMS.lf | sha256sum -c -)
echo "${API_SHA256}  ${TEMP_DIR}/${RPM_NAME}" | sha256sum -c -

# The RPM is signed with an upstream OpenPGP key not bundled in Fedora; integrity
# is checked above against both SHA256SUMS.txt and the GitHub API digest.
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
