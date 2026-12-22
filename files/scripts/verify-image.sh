#!/usr/bin/env bash
# Final build-time invariant gate for both justin-os (Kinoite) and
# justin-os-surface (Silverblue). Runs last so all checks—including Qt/KDE
# imports, Canon native bindings, Cutline, fonts, services, and kernel/initramfs—test
# the exact final shipped image state.
set -euo pipefail

fail() {
  printf 'verify-image: FAIL: %s\n' "$*" >&2
  exit 1
}

assert_file() {
  [[ -s "$1" ]] || fail "missing or empty file: $1"
}

assert_exec() {
  [[ -x "$1" ]] || fail "missing or non-executable binary: $1"
}

assert_enabled() {
  local unit="$1"
  local state
  state=$(systemctl is-enabled "${unit}" 2>/dev/null || true)
  [[ "${state}" == "enabled" ]] || fail "systemd unit not enabled (${state:-unknown}): ${unit}"
}

assert_masked() {
  local unit="$1"
  local state
  state=$(systemctl is-enabled "${unit}" 2>/dev/null || true)
  [[ "${state}" == "masked" ]] || fail "systemd unit not masked (${state:-unknown}): ${unit}"
}

echo "verify-image: checking common invariants..."

# 1. No stray placeholder files
[[ ! -e /etc/.gitkeep ]] || fail "stray /etc/.gitkeep present in image"

# 2. Capture groups seeded in /usr/lib/group without /etc/group duplicates
grep -q '^wireshark:x:850:' /usr/lib/group || fail "wireshark:850 missing from /usr/lib/group"
grep -q '^usbmon:x:851:' /usr/lib/group || fail "usbmon:851 missing from /usr/lib/group"
! grep -q '^wireshark:' /etc/group || fail "duplicate wireshark group in /etc/group"
! grep -q '^usbmon:' /etc/group || fail "duplicate usbmon group in /etc/group"

# 3. Native Firefox removed (Flatpak Firefox used on both variants)
! rpm -q firefox >/dev/null 2>&1 || fail "native firefox RPM should not be installed"
! rpm -q firefox-langpacks >/dev/null 2>&1 || fail "native firefox-langpacks RPM should not be installed"

# 4. Build-only third-party repos disabled/cleaned up so client-side layering stays resilient
[[ ! -e /etc/yum.repos.d/vscode.repo ]] || fail "build-only repo file was not cleaned up: /etc/yum.repos.d/vscode.repo"
[[ ! -e /etc/yum.repos.d/linux-surface.repo ]] || fail "build-only repo file was not cleaned up: /etc/yum.repos.d/linux-surface.repo"
enabled_repos=$(dnf repolist --enabled 2>/dev/null | awk '{print $1}' || true)
if grep -qiE '^(code|linux-surface|copr:.*scottames:ghostty)$' <<< "${enabled_repos}"; then
  fail "build-only third-party repo left enabled: ${enabled_repos}"
fi

# 5. Memory management services
assert_enabled earlyoom.service
assert_masked systemd-oomd.service

# 6. Canon UFR II driver, Canon Control Center, runtime CLI/Python/Qt6/CanoFine, and MF753 queue
assert_exec /usr/lib/cups/filter/rastertoufr2
[[ "$(rpm -qf --qf '%{NAME}' /usr/lib/cups/filter/rastertoufr2)" == "canon-control-center" ]] \
  || fail "rastertoufr2 should come from canon-control-center, not Canon's UFR II driver"
rpm -q cnrdrvcups-ufr2-uk >/dev/null 2>&1 || fail "Canon UFR II driver RPM not installed"
assert_exec /usr/lib/cups/filter/canon-cpca-wrapper
assert_exec /usr/bin/cnrsdrvufr2
assert_exec /usr/bin/canon-cc
assert_exec /usr/bin/canon-print
assert_exec /usr/libexec/justin-os-canon-queue
[[ -d /usr/share/caepcm/ufr2 ]] || fail "missing /usr/share/caepcm/ufr2"
[[ -e /usr/lib64/libcaepcmufr2.so.1 || -e /usr/lib/libcaepcmufr2.so.1 ]] || fail "libcaepcmufr2.so.1 missing"
assert_file /usr/share/cups/model/CNRCUPSMF750C2ZS.ppd
assert_file /usr/share/cups/model/CNRCUPSMF750ZS_FULL.ppd
assert_file /usr/share/cups/model/CNRCUPSMF750ZS_FULLBLEED.ppd
assert_file /usr/share/applications/io.github.zoro11031.CanonControlCenter.desktop
assert_file /usr/share/icons/hicolor/scalable/apps/io.github.zoro11031.CanonControlCenter.svg
assert_file /etc/environment.d/60-canon-cc.conf
assert_file /etc/profile.d/canon-cc.sh
assert_enabled canon-mf753-queue.service

for bin in gs pdfinfo pdftoppm rsvg-convert snmpget avahi-browse lpadmin lpstat cupsfilter canon-cc canon-print; do
  command -v "${bin}" >/dev/null 2>&1 || fail "missing required Canon runtime tool: ${bin}"
done

shopt -s nullglob
canon_profiles=(/usr/share/canon-cc/profiles/*.json)
shopt -u nullglob
(( ${#canon_profiles[@]} >= 5 )) || fail "expected >=5 Canon profiles, found ${#canon_profiles[@]}"

# End-to-end headless import, native CanoFine, Qt 6, image/CUPS bindings, and profile check
# (-B avoids writing __pycache__ into /usr/share/canon-cc)
PYTHONPATH="/usr/share/canon-cc" \
CANON_CC_PROFILE_PATH="/usr/share/canon-cc/profiles" \
QT_QPA_PLATFORM=offscreen \
python3 -B - <<'PY'
import ctypes
import cups
import numpy
import requests
from PIL import Image
from PySide6 import QtWidgets

import canon_cc.calibration
import canon_cc.canofine
import canon_cc.cli
import canon_cc.device
import canon_cc.images
import canon_cc.inject
import canon_cc.profiles
import canon_cc.raster_stage
import canon_cc.snmp
import canon_cc.testsheets

ctypes.CDLL("libcaepcmufr2.so.1")

loaded = canon_cc.profiles.all_profiles()
expected = {"300 gsm Cardstock", "310 gsm Cardstock", "330 gsm Cardstock", "300 gsm Foil"}
missing = expected - set(loaded)
if missing:
    raise SystemExit(f"missing shipped Canon profiles: {sorted(missing)}")

print(f"verify-image: Canon runtime verified (Qt 6, Pillow, pycups, CanoFine, {len(loaded)} profiles)")
PY

# 7. Cutline from its release RPM, with USB rules and a headless dry-run cut
rpm -q cutline >/dev/null 2>&1 || fail "cutline RPM not installed"
assert_exec /usr/bin/cutline
assert_file /usr/share/applications/io.github.zoro11031.Cutline.desktop
assert_file /usr/lib/udev/rules.d/70-cutline.rules
cutline_home=$(mktemp -d)
HOME="${cutline_home}" QT_QPA_PLATFORM=offscreen cutline cut --dry-run >/dev/null \
  || { rm -rf "${cutline_home}"; fail "cutline cut --dry-run failed"; }
rm -rf "${cutline_home}"
echo "verify-image: Cutline $(rpm -q --qf '%{VERSION}' cutline) verified"

# 8. Fonts and icon cache
shopt -s nullglob
ms_fonts=(/usr/share/fonts/msttcore/*.ttf)
shopt -u nullglob
(( ${#ms_fonts[@]} >= 50 )) || fail "expected >=50 MS Core Fonts, found ${#ms_fonts[@]}"
for req_font in arial.ttf times.ttf cour.ttf calibri.ttf tahoma.ttf; do
  assert_file "/usr/share/fonts/msttcore/${req_font}"
done
for nf_dir in cascadia-code hack iosevka source-code-pro meslolgs-nf; do
  shopt -s nullglob
  nf_files=(/usr/share/fonts/nerd-fonts/"${nf_dir}"/*.ttf /usr/share/fonts/nerd-fonts/"${nf_dir}"/*.otf)
  shopt -u nullglob
  (( ${#nf_files[@]} > 0 )) || fail "no font files found in /usr/share/fonts/nerd-fonts/${nf_dir}"
done
assert_file /usr/share/icons/hicolor/icon-theme.cache

# 9. No broken symlinks in multi-user.target.wants
shopt -s nullglob
for link in /etc/systemd/system/multi-user.target.wants/*; do
  [[ -e "${link}" ]] || fail "broken symlink in multi-user.target.wants: ${link}"
done
shopt -u nullglob

# 10. Variant-specific checks
if rpm -q kernel-surface >/dev/null 2>&1; then
  echo "verify-image: checking Surface (Silverblue) invariants..."
  [[ ! -e /usr/lib/systemd/system/update-hosts.service ]] || fail "update-hosts.service should not be present on Surface"
  ! rpm -q kernel-surface-default-watchdog >/dev/null 2>&1 || fail "kernel-surface-default-watchdog should not be installed on OSTree"
  assert_enabled thermald.service
  rpm -q libwacom-surface >/dev/null 2>&1 || fail "libwacom-surface not installed"
  ! rpm -q libwacom >/dev/null 2>&1 || fail "stock libwacom should be replaced by libwacom-surface"
  ! rpm -q kernel-core >/dev/null 2>&1 || fail "stock Fedora kernel-core should be removed on Surface"

  shopt -s nullglob
  kdirs=(/usr/lib/modules/*)
  shopt -u nullglob
  (( ${#kdirs[@]} == 1 )) || fail "expected exactly 1 kernel directory under /usr/lib/modules, found ${#kdirs[@]}: ${kdirs[*]}"
  [[ "${kdirs[0]}" == *surface* ]] || fail "remaining kernel directory is not linux-surface: ${kdirs[0]}"
  initramfs="${kdirs[0]}/initramfs.img"
  assert_file "${initramfs}"
  initramfs_bytes=$(stat -c '%s' "${initramfs}")
  (( initramfs_bytes > 10485760 )) || fail "initramfs.img looks suspiciously small (${initramfs_bytes} bytes): ${initramfs}"

  # StencilCraft nightly from its release RPM, with a headless CLI dry-run cut
  rpm -q stencilcraft-nightly >/dev/null 2>&1 || fail "stencilcraft-nightly RPM not installed"
  assert_exec /usr/bin/stencilcraft-nightly
  assert_exec /usr/bin/stencilcraft-nightly-cli
  assert_file /usr/share/applications/ai.storyteller.stencilcraft.nightly-v1.desktop
  assert_file /usr/share/icons/hicolor/256x256/apps/ai.storyteller.stencilcraft.nightly-v1.png
  sc_tmp=$(mktemp -d)
  if ! { stencilcraft-nightly-cli make-starter --out "${sc_tmp}/starter.stencilcraft" >/dev/null \
    && stencilcraft-nightly-cli cut --in "${sc_tmp}/starter.stencilcraft" >/dev/null; }; then
    rm -rf "${sc_tmp}"
    fail "stencilcraft-nightly-cli dry-run cut failed"
  fi
  rm -rf "${sc_tmp}"
  echo "verify-image: StencilCraft $(rpm -q --qf '%{VERSION}' stencilcraft-nightly) verified"
else
  echo "verify-image: checking Desktop (Kinoite) invariants..."
  [[ -L /bin/sh && "$(readlink -f /bin/sh)" == "/usr/bin/dash" ]] || fail "/bin/sh does not resolve to /usr/bin/dash"
  /bin/sh -c 'true' || fail "/bin/sh failed basic execution check"
  assert_file /etc/pki/rpm-gpg/MICROSOFT.asc
  assert_exec /usr/libexec/justin-os-update-hosts
  assert_enabled update-hosts.service
  assert_enabled docker.service
  assert_enabled libvirtd.service
  assert_enabled tailscaled.service
  rpm -q code ghostty micro >/dev/null 2>&1 || fail "expected desktop packages (code, ghostty, micro) missing"

  kf6_versions=$(rpm -qa 'kf6-*' --qf '%{NAME} %{VERSION}\n' | awk '$1 != "kf6-filesystem" && $2 ~ /^6\./ {print $2}' | sort -u)
  [[ -n "${kf6_versions}" && $(wc -l <<< "${kf6_versions}") -eq 1 ]] || fail "mixed or missing KDE Frameworks versions: ${kf6_versions}"
fi

echo "verify-image: all invariants verified cleanly"
