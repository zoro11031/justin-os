#!/usr/bin/env bash
# Install the newest Canon Control Center release RPM from the private
# canon-printer-suite repository, plus the calibrated paper/foil profiles from
# the same tag's source tree. The RPM does not ship the profiles because they
# are specific to this printer setup.
set -euo pipefail

readonly REPO="zoro11031/canon-printer-suite"
readonly API="https://api.github.com/repos/${REPO}"
readonly TOKEN_FILE="/tmp/canon-suite-token"
readonly APP_ID="io.github.zoro11031.CanonControlCenter"
readonly PROFILES_DIR="/usr/share/canon-cc/profiles"

[[ -s "${TOKEN_FILE}" ]] || { echo "install-canon-cc: CANON_SUITE_TOKEN is not set" >&2; exit 1; }

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

# Pass the token to curl from a file so it never appears in a process listing.
install -m600 /dev/null "${TEMP_DIR}/auth"
printf 'Authorization: Bearer %s\n' "$(tr -d '[:space:]' < "${TOKEN_FILE}")" > "${TEMP_DIR}/auth"

gh_curl() {
  local rc=0
  curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 \
    -H "@${TEMP_DIR}/auth" -H "X-GitHub-Api-Version: 2022-11-28" "$@" || rc=$?
  # Retry once over IPv4 if a container route fails to connect (exit 7).
  # Never pass -v here because the request carries a bearer token.
  if (( rc == 7 )); then
    echo "install-canon-cc: connect failed, retrying over IPv4" >&2
    curl -fsSL -4 --retry 2 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 \
      -H "@${TEMP_DIR}/auth" -H "X-GitHub-Api-Version: 2022-11-28" "$@"
    return $?
  fi
  return "${rc}"
}

gh_curl -H "Accept: application/vnd.github+json" -o "${TEMP_DIR}/release.json" "${API}/releases/latest"

# Prints: tag, asset id, asset name, sha256 of the x86_64 RPM.
read -r TAG ASSET_ID RPM_NAME SHA256 < <(python3 -I - "${TEMP_DIR}/release.json" <<'PY'
import json, re, sys
release = json.load(open(sys.argv[1]))
pattern = re.compile(r"^canon-control-center-\d+(\.\d+)+-\d+(\.fc\d+)?\.x86_64\.rpm$")
assets = [a for a in release["assets"] if pattern.match(a["name"])]
if len(assets) != 1:
    sys.exit(f"install-canon-cc: expected one x86_64 RPM in {release['tag_name']}, found {[a['name'] for a in assets]}")
asset = assets[0]
digest = asset.get("digest") or ""
if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
    sys.exit(f"install-canon-cc: {asset['name']} has no sha256 digest")
print(release["tag_name"], asset["id"], asset["name"], digest.removeprefix("sha256:"))
PY
)

echo "install-canon-cc: installing ${RPM_NAME} from ${TAG}"
gh_curl -H "Accept: application/octet-stream" -o "${TEMP_DIR}/${RPM_NAME}" "${API}/releases/assets/${ASSET_ID}"
echo "${SHA256}  ${TEMP_DIR}/${RPM_NAME}" | sha256sum -c -

# The RPM ships its own libcups-free rastertoufr2, which must replace the one
# from Canon's UFR II driver (installed earlier by install-canon-ufr2.sh). Canon's
# package stays for cnrsdrvufr2 and libcaepcmufr2. The RPM is unsigned; its
# integrity is checked above against the release asset's SHA-256. Its
# dependencies are installed by the dnf module in canon-suite.yml.
rpm -Uvh --replacefiles --nosignature "${TEMP_DIR}/${RPM_NAME}"
[[ "$(rpm -qf --qf '%{NAME}' /usr/lib/cups/filter/rastertoufr2)" == "canon-control-center" ]] || {
  echo "install-canon-cc: rastertoufr2 is not owned by canon-control-center" >&2
  exit 1
}

# Calibrated profiles from the same tag, exposed through CANON_CC_PROFILE_PATH.
gh_curl -o "${TEMP_DIR}/source.tar.gz" "${API}/tarball/${TAG}"
install -d "${TEMP_DIR}/source"
tar -xzf "${TEMP_DIR}/source.tar.gz" -C "${TEMP_DIR}/source" --strip-components=1 --wildcards '*/profiles/*.json'
shopt -s nullglob
profile_files=("${TEMP_DIR}"/source/profiles/*.json)
shopt -u nullglob
if (( ${#profile_files[@]} == 0 )); then
  echo "install-canon-cc: no profile JSON files found in ${TAG}" >&2
  exit 1
fi
rm -rf "${PROFILES_DIR}"
install -d "${PROFILES_DIR}"
install -pm 0644 -t "${PROFILES_DIR}" "${profile_files[@]}"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "/usr/share/applications/${APP_ID}.desktop"
fi

# Rebuild the hicolor icon index and desktop MIME database because ostree
# flattens mtimes to the epoch, so stale caches are never detected automatically.
gtk-update-icon-cache -f -t /usr/share/icons/hicolor
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications
fi

echo "install-canon-cc: installed ${RPM_NAME} with ${#profile_files[@]} profiles"
