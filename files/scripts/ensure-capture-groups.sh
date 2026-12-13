#!/usr/bin/env bash
# Seed the capture groups that layered wireshark-cli needs.
#
# rpm-ostree resolves a layered package's file groups against the image's
# /usr/lib/group, so the groups go there, with fixed GIDs far below the
# range Fedora allocates system groups from (999 downwards): Fedora 45 took
# the old dynamic pick, 964, for systemd-coredump.
set -euo pipefail

log() {
  printf 'ensure-capture-groups: %s\n' "$*"
}

die() {
  printf 'ensure-capture-groups: ERROR: %s\n' "$*" >&2
  exit 1
}

ensure_group() {
  local name="$1"
  local gid="$2"
  local owner

  # A groupadd in an earlier build step puts the group in /etc/group, where
  # layering does not look; drop it so /usr/lib/group is the only copy.
  sed -i "/^${name}:/d" /etc/group /etc/gshadow

  if grep -q "^${name}:x:${gid}:" /usr/lib/group; then
    log "Group '${name}' already has GID ${gid}."
    return
  fi
  grep -q "^${name}:" /usr/lib/group && die "Group '${name}' exists in /usr/lib/group with a different GID."

  owner=$(awk -F: -v gid="${gid}" '$3 == gid {print $1; exit}' /usr/lib/group /etc/group)
  [[ -z "${owner}" ]] || die "GID ${gid} for '${name}' is already used by '${owner}'."

  echo "${name}:x:${gid}:" >> /usr/lib/group
  log "Added group '${name}' with GID ${gid} to /usr/lib/group."
}

ensure_group wireshark 850
ensure_group usbmon 851
