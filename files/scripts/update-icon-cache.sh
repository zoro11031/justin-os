#!/usr/bin/env bash
# Rebuild the hicolor icon index and desktop MIME database after scripts drop
# icons and .desktop entries into /usr/share. ostree flattens mtimes to the
# epoch, so stale caches are never detected automatically.
set -euo pipefail

gtk-update-icon-cache -f -t /usr/share/icons/hicolor

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications
fi
