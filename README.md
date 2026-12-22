# justin-os &nbsp; [![build](https://github.com/zoro11031/justin-os/actions/workflows/build.yml/badge.svg)](https://github.com/zoro11031/justin-os/actions/workflows/build.yml)

Personal Fedora Atomic images built on Universal Blue (`latest`) with BlueBuild, tuned for daily use with consistent printing, font, and Flatpak configurations across desktop and Surface hardware.

---

## Variants

| Image | Desktop | Highlights |
| --- | --- | --- |
| `justin-os` | KDE Plasma (Kinoite) | `/bin/sh` → `dash`, zsh, Ghostty, VS Code, Docker/libvirt, Canon MF753Cdw II suite, Cutline, MS & Nerd Fonts |
| `justin-os-surface` | GNOME (Silverblue + `linux-surface`) | Surface Pro 7 kernel/touch/stylus (`iptsd`, `libwacom-surface`, `thermald`), Canon MF753Cdw II suite, Cutline, StencilCraft, MS & Nerd Fonts |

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
- Canon Control Center (`canon-cc` Qt 6 GUI and `canon-print` CLI), extended PPDs, CUPS post-filter, and a `rastertoufr2` filter that does not link libcups, installed from the newest [canon-printer-suite](https://github.com/zoro11031/canon-printer-suite) release RPM. Its `rastertoufr2` replaces the one from Canon's driver. The repository is private, so the build reads the `CANON_SUITE_TOKEN` secret: a fine-grained token with read-only Contents access to that repository.
- Full runtime support for PDF, raster images (`python3-pillow`), SVGs (`rsvg-convert`), native CUPS (`python3-cups`), SNMP, and mDNS discovery (`avahi-browse`)
- System-wide calibrated cardstock/foil profiles from the same release tag (the RPM does not ship them) in `/usr/share/canon-cc/profiles` exposed via `CANON_CC_PROFILE_PATH` (user profiles in `~/.config/canon-cc/profiles` override them)
- First-boot `MF753` CUPS queue creation (`canon-mf753-queue.service`, skipped on subsequent boots via `ConditionPathExists` once created)

---

## Cutline

Both images install [Cutline](https://github.com/zoro11031/cutline), a design, print, and cut application for Silhouette cutters, from the newest release RPM (`recipes/cutline.yml`). The script accepts either `x86_64` or `noarch` release RPMs and verifies the download against the release's `SHA256SUMS`. The RPM includes the udev rules for USB access to the cutter.

---

## StencilCraft

The Surface image installs [StencilCraft](https://github.com/storytold/stencilcraft), a stencil and cutting-prep application, from the newest non-draft nightly release RPM (`recipes/stencilcraft.yml`). The download is verified against both `SHA256SUMS.txt` and the GitHub API asset digest. Upstream currently ships nightly pre-releases only, so the installed binaries are `stencilcraft-nightly` and `stencilcraft-nightly-cli`. The RPM does not ship udev rules.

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
