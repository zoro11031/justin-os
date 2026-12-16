# justin-os &nbsp; [![build](https://github.com/zoro11031/justin-os/actions/workflows/build.yml/badge.svg)](https://github.com/zoro11031/justin-os/actions/workflows/build.yml)

Personal Fedora Atomic images built on Universal Blue (`latest`) with BlueBuild, tuned for daily use with consistent printing, font, and Flatpak configurations across desktop and Surface hardware.

---

## Variants

| Image | Desktop | Highlights |
| --- | --- | --- |
| `justin-os` | KDE Plasma (Kinoite) | `/bin/sh` → `dash`, zsh, Ghostty, VS Code, Docker/libvirt, Canon MF753Cdw II suite, MS & Nerd Fonts |
| `justin-os-surface` | GNOME (Silverblue + `linux-surface`) | Surface Pro 7 kernel/touch/stylus (`iptsd`, `libwacom-surface`, `thermald`), Canon MF753Cdw II suite, MS & Nerd Fonts |

---

## Quick Start

1. Begin from any Fedora Atomic base (Silverblue/Kinoite/uBlue).
2. Rebase, reboot, then move to the signed image:

   ```bash
   rpm-ostree rebase ostree-unverified-registry:ghcr.io/zoro11031/justin-os:latest
   systemctl reboot
   rpm-ostree rebase ostree-image-signed:docker://ghcr.io/zoro11031/justin-os:latest
   systemctl reboot
   ```

   Use `justin-os-surface` in place of `justin-os` for Surface hardware.

3. Confirm the deployment with `rpm-ostree status`.

---

## Canon MF753Cdw II Support

Both images include the full Canon printing stack (`recipes/canon-suite.yml`):

- Canon UFR II driver (`cnrdrvcups-ufr2-uk` v6.40) with native CanoFine libraries (`libcaepcmufr2.so.1`)
- Canon Control Center (`canon-cc` Qt 6 GUI and `canon-print` CLI), extended PPDs, and CUPS post-filter
- Full runtime support for PDF, raster images (`python3-pillow`), SVGs (`rsvg-convert`), native CUPS (`python3-cups`), SNMP, and mDNS discovery (`avahi-browse`)
- System-wide calibrated cardstock/foil profiles in `/usr/share/canon-cc/profiles` exposed via `CANON_CC_PROFILE_PATH` (user profiles in `~/.config/canon-cc/profiles` override them)
- First-boot `MF753` CUPS queue creation (`canon-mf753-queue.service`, skipped on subsequent boots via `ConditionPathExists` once created)

---

## Surface Extras

The Surface variant (`recipes/recipe-surface.yml`) layers:

- `linux-surface` kernel, `iptsd`, `libwacom-surface`, `surface-secureboot`, and `thermald` with rebuilt `initramfs`
- Touch/stylus-friendly Flatpaks (`recipes/flatpaks-surface.yml`: Xournal++, Krita, GNOME Core apps, and browsers)

If Secure Boot is enabled on Surface hardware, enroll the MOK once after rebasing:

```bash
sudo mokutil --import /usr/share/surface-secureboot/surface.cer
```

---

## Notes

- Custom layers are squashed (`squash: true`) on top of the Universal Blue base layers to eliminate intermediate `rpmdb` and build-scaffolding bloat while preserving upstream base layer sharing.
- Microsoft Core Fonts, Nerd Fonts (Mono), and MesloLGS NF are downloaded concurrently over HTTPS with pinned SHA256 verification (`files/scripts/install-fonts.sh`).
- Flatpaks are installed via `default-flatpaks@v1` (`recipes/flatpaks-desktop.yml`, `recipes/flatpaks-surface.yml`) and kept up to date by the base Universal Blue image timers.
- On `justin-os`, `/bin/sh` points to `dash` for POSIX speed; scripts requiring bash should use `#!/usr/bin/env bash`.
- `ensure-capture-groups.sh` seeds fixed `wireshark` (850) and `usbmon` (851) GIDs in `/usr/lib/group` so `wireshark-cli` can be layered cleanly with `rpm-ostree`.
- Run `python3 scripts/validate-repo.py` locally to verify recipe schemas, SHA256 digests, keys, systemd units, and package deduplication.
