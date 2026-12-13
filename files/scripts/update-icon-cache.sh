#!/usr/bin/env bash
# Rebuild the hicolor icon index after scripts drop icons into it.
# ostree flattens every mtime to the epoch, so a stale cache is never
# detected as stale and icons missing from it never show up.
set -euo pipefail

gtk-update-icon-cache -f -t /usr/share/icons/hicolor
