#!/usr/bin/env bash
# python3-pyside6 pins an exact Qt, so installing it can upgrade Qt and only
# part of KDE Frameworks; the kf6 packages require sonames, not versions, and
# a mixed set breaks Plasma at runtime (missing KCoreAddons symbols).
set -euo pipefail

dnf -y upgrade 'kf6-*'

versions=$(rpm -qa 'kf6-*' --qf '%{NAME} %{VERSION}\n' | awk '$1 != "kf6-filesystem" && $2 ~ /^6\./ {print $2}' | sort -u)
if [[ -z "${versions}" ]]; then
  echo "sync-kde-frameworks: ERROR: no KDE Frameworks 6 packages found" >&2
  exit 1
fi
if [[ $(wc -l <<< "${versions}") -ne 1 ]]; then
  echo "sync-kde-frameworks: mixed KDE Frameworks versions:" >&2
  rpm -qa 'kf6-*' --qf '%{NAME} %{VERSION}\n' | sort -k2 >&2
  exit 1
fi
echo "sync-kde-frameworks: all KDE Frameworks at ${versions}"
