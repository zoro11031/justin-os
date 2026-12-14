#!/usr/bin/env bash
# Change system shell /bin/sh to dash.
set -euo pipefail

echo "Changing /bin/sh to dash..."

if [[ ! -x /usr/bin/dash ]]; then
  echo "ERROR: /usr/bin/dash is missing or not executable; refusing to change /bin/sh" >&2
  exit 1
fi

ln -sfn /usr/bin/dash /bin/sh

if [[ -L /bin/sh ]] && [[ "$(readlink /bin/sh)" == "/usr/bin/dash" ]] && /bin/sh -c 'true'; then
  echo "Successfully changed /bin/sh to dash"
  ls -l /bin/sh
else
  echo "ERROR: Failed to verify /bin/sh -> /usr/bin/dash" >&2
  exit 1
fi
