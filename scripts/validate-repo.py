#!/usr/bin/env python3
"""Validate BlueBuild recipes, scripts, keys, systemd units, and repo hygiene."""

from __future__ import annotations

import os
import pathlib
import re
import shutil
import subprocess
import sys

import yaml

ROOT = pathlib.Path(__file__).resolve().parent.parent
RECIPES_DIR = ROOT / "recipes"
SCRIPTS_DIR = ROOT / "files" / "scripts"
ENTRYPOINTS = ("recipe.yml", "recipe-surface.yml")
MICROSOFT_KEY_PATH = ROOT / "files" / "desktop" / "etc" / "pki" / "rpm-gpg" / "MICROSOFT.asc"
EXPECTED_MICROSOFT_FPR = "BC528686B50D79E339D3721CEB3E94ADBE1229CF"


def check_sha256_digests(errors: list[str]) -> None:
    for sh in sorted(SCRIPTS_DIR.glob("*.sh")):
        for lineno, line in enumerate(sh.read_text().splitlines(), 1):
            for m in re.finditer(r'(?:SHA256|\[[^\]]+\])="([0-9a-fA-F]{32,})"', line):
                if len(m.group(1)) != 64:
                    errors.append(
                        f"{sh.relative_to(ROOT)}:{lineno}: SHA256 digest length is {len(m.group(1))}, expected 64"
                    )


def check_keys(errors: list[str]) -> None:
    cosign = ROOT / "cosign.pub"
    if not cosign.is_file() or "BEGIN PUBLIC KEY" not in cosign.read_text():
        errors.append("cosign.pub is missing or not a valid PEM public key")

    if not MICROSOFT_KEY_PATH.is_file() or "BEGIN PGP PUBLIC KEY BLOCK" not in MICROSOFT_KEY_PATH.read_text():
        errors.append(f"{MICROSOFT_KEY_PATH.relative_to(ROOT)} is missing or not a valid PGP public key")
        return

    if shutil.which("gpg"):
        proc = subprocess.run(
            ["gpg", "--with-colons", "--show-keys", str(MICROSOFT_KEY_PATH)],
            capture_output=True,
            text=True,
            check=False,
        )
        if proc.returncode != 0:
            errors.append(f"gpg failed to inspect {MICROSOFT_KEY_PATH.relative_to(ROOT)}: {proc.stderr.strip()}")
            return
        fpr = ""
        for line in proc.stdout.splitlines():
            if line.startswith("fpr:"):
                fpr = line.split(":")[9].upper()
                break
        if fpr != EXPECTED_MICROSOFT_FPR:
            errors.append(
                f"{MICROSOFT_KEY_PATH.relative_to(ROOT)}: fingerprint {fpr or '<none>'} != expected {EXPECTED_MICROSOFT_FPR}"
            )


def check_repo_hygiene(errors: list[str]) -> None:
    for root_name in ("files/system", "files/desktop"):
        root_path = ROOT / root_name
        if not root_path.is_dir():
            continue
        for gk in root_path.rglob(".gitkeep"):
            errors.append(f"stray placeholder shipped into image root: {gk.relative_to(ROOT)}")

        for unit in sorted(root_path.rglob("*.service")):
            text = unit.read_text()
            for section in ("[Unit]", "[Service]", "[Install]"):
                if section not in text:
                    errors.append(f"{unit.relative_to(ROOT)}: missing {section} section")
            for m in re.finditer(r"^ExecStart=(/usr/libexec/\S+)", text, re.MULTILINE):
                rel_exec = m.group(1).lstrip("/")
                target = root_path / rel_exec
                if not target.is_file():
                    errors.append(f"{unit.relative_to(ROOT)}: ExecStart target missing: {target.relative_to(ROOT)}")
                elif not os.access(target, os.X_OK):
                    errors.append(f"{unit.relative_to(ROOT)}: ExecStart target not executable: {target.relative_to(ROOT)}")


def check_recipes(errors: list[str]) -> None:
    parsed_recipes: dict[str, dict] = {}
    referenced_scripts: set[str] = set()
    referenced_from_files: set[str] = set()

    for yml in sorted(ROOT.rglob("*.yml")):
        if ".git" in yml.parts:
            continue
        raw = yml.read_text()
        if not raw.endswith("\n"):
            errors.append(f"{yml.relative_to(ROOT)}: missing trailing newline")
        try:
            data = yaml.safe_load(raw)
        except Exception as exc:  # noqa: BLE001
            errors.append(f"Invalid YAML in {yml.relative_to(ROOT)}: {exc}")
            continue

        if yml.parent != RECIPES_DIR:
            continue

        parsed_recipes[yml.name] = data if isinstance(data, dict) else {}
        head = "\n".join(raw.splitlines()[:2])
        if "$schema=" not in head:
            errors.append(f"{yml.relative_to(ROOT)}: missing $schema header")

        modules = data.get("modules", [data]) if isinstance(data, dict) else []
        for mod in modules:
            if not isinstance(mod, dict):
                continue
            if "from-file" in mod:
                ref = mod["from-file"]
                referenced_from_files.add(ref)
                target = RECIPES_DIR / ref
                if not target.is_file():
                    errors.append(f"{yml.relative_to(ROOT)}: missing from-file target {target.relative_to(ROOT)}")
            if mod.get("type") == "rpm-ostree":
                errors.append(f"{yml.relative_to(ROOT)}: deprecated rpm-ostree module found; use dnf")
            if mod.get("type") == "script":
                for s in mod.get("scripts", []):
                    referenced_scripts.add(s)
                    target = SCRIPTS_DIR / s
                    if not target.is_file():
                        errors.append(f"{yml.relative_to(ROOT)}: missing script {target.relative_to(ROOT)}")
            if mod.get("type") == "files":
                for f in mod.get("files", []):
                    target = ROOT / "files" / f["source"]
                    if not target.is_dir():
                        errors.append(f"{yml.relative_to(ROOT)}: missing files source {target.relative_to(ROOT)}")
            if mod.get("type") == "dnf":
                repo_files = (mod.get("repos") or {}).get("files", [])
                if isinstance(repo_files, dict):
                    repo_files = repo_files.get("add", [])
                for rf in repo_files:
                    if not rf.startswith(("http://", "https://")):
                        target = ROOT / "files" / "dnf" / rf
                        if not target.is_file():
                            errors.append(f"{yml.relative_to(ROOT)}: missing local dnf repo {target.relative_to(ROOT)}")

    # Check for orphaned scripts and helper recipe files
    for sh in sorted(SCRIPTS_DIR.glob("*.sh")):
        if sh.name not in referenced_scripts:
            errors.append(f"orphaned script not referenced by any recipe: {sh.relative_to(ROOT)}")

    for name in sorted(parsed_recipes):
        if name not in ENTRYPOINTS and name not in referenced_from_files:
            errors.append(f"orphaned helper recipe not referenced via from-file: recipes/{name}")

    # Check for duplicate DNF install packages across expanded entrypoint recipes
    def expand_modules(recipe_name: str, seen: set[str]) -> list[tuple[str, dict]]:
        if recipe_name in seen or recipe_name not in parsed_recipes:
            return []
        seen.add(recipe_name)
        data = parsed_recipes[recipe_name]
        mods = data.get("modules", [data]) if isinstance(data, dict) else []
        expanded: list[tuple[str, dict]] = []
        for mod in mods:
            if not isinstance(mod, dict):
                continue
            if "from-file" in mod:
                expanded.extend(expand_modules(mod["from-file"], seen))
            else:
                expanded.append((recipe_name, mod))
        return expanded

    for entry in ENTRYPOINTS:
        if entry not in parsed_recipes:
            errors.append(f"missing expected entrypoint recipe: recipes/{entry}")
            continue
        seen_pkgs: dict[str, str] = {}
        for source_file, mod in expand_modules(entry, set()):
            if mod.get("type") != "dnf":
                continue
            install = mod.get("install") or {}
            pkgs = install.get("packages", []) if isinstance(install, dict) else install
            for pkg in pkgs:
                if pkg in seen_pkgs:
                    errors.append(
                        f"recipes/{entry}: duplicate dnf install package '{pkg}' (in recipes/{seen_pkgs[pkg]} and recipes/{source_file})"
                    )
                else:
                    seen_pkgs[pkg] = source_file


def main() -> int:
    errors: list[str] = []
    check_sha256_digests(errors)
    check_keys(errors)
    check_repo_hygiene(errors)
    check_recipes(errors)

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        return 1

    print("All recipes, scripts, keys, systemd units, and repo hygiene checks passed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
