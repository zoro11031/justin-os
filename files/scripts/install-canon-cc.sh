#!/usr/bin/env bash
set -euo pipefail

readonly VERSION="v0.1.3"
readonly REPO="git@github.com:zoro11031/canon-printer-suite.git"
readonly KEY_FILE="/tmp/canon-suite-key"
readonly GITHUB_HOST_KEY="github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl"

[[ -s "${KEY_FILE}" ]] || { echo "install-canon-cc: CANON_SUITE_DEPLOY_KEY is not set" >&2; exit 1; }

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

install -m600 "${KEY_FILE}" "${TEMP_DIR}/key"
echo "${GITHUB_HOST_KEY}" > "${TEMP_DIR}/known_hosts"
export GIT_SSH_COMMAND="ssh -i ${TEMP_DIR}/key -o IdentitiesOnly=yes -o UserKnownHostsFile=${TEMP_DIR}/known_hosts"

git clone -q --depth 1 --branch "${VERSION}" "${REPO}" "${TEMP_DIR}/suite"
"${TEMP_DIR}/suite/install.sh"

test -x /usr/lib/cups/filter/canon-cpca-wrapper
test -f /usr/share/cups/model/CNRCUPSMF750ZS_FULL.ppd
