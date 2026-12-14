# SPDX-License-Identifier: GPL-3.0-or-later
# Post-package setup for optional installer choices (Flathub remote, Snap, apt components).
from __future__ import annotations

import os
import subprocess

import libcalamares

pretty_name = "MarvinOS optional extras setup"


def _target_root() -> str:
    root = libcalamares.globalstorage.value("rootMountPoint") or "/tmp/calamares-root"
    return str(root)


def _in_target(cmd: list[str]) -> subprocess.CompletedProcess:
    root = _target_root()
    return subprocess.run(
        ["chroot", root, *cmd],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )


def _selected_ids() -> set[str]:
    """Recover packagechooser selections from GlobalStorage."""
    gs = libcalamares.globalstorage
    ids: set[str] = set()

    # method: packages may store under packageOperations / various keys
    for key in (
        "packagechooser_packagechooser",
        "packagechooser_marvinos-extras",
        "packagechooser",
    ):
        val = gs.value(key)
        if isinstance(val, str) and val.strip():
            for part in val.split(","):
                part = part.strip()
                if part:
                    ids.add(part)

    # packages module queue — detect by package names if ids missing
    ops = gs.value("packageOperations") or []
    pkg_names: set[str] = set()
    if isinstance(ops, list):
        for op in ops:
            if not isinstance(op, dict):
                continue
            for p in op.get("install") or op.get("packages") or []:
                pkg_names.add(str(p))

    if "flatpak" in pkg_names:
        ids.add("flathub")
    if "snapd" in pkg_names:
        ids.add("snap")
    if "firmware-linux-nonfree" in pkg_names or "firmware-misc-nonfree" in pkg_names:
        ids.add("nonfree-firmware")

    # Also accept explicit GS flags
    if gs.value("marvinos_passwordless_sudo") in (True, "true", "1", 1):
        ids.add("passwordless-sudo")

    return ids


def _setup_passwordless_sudo() -> None:
    """NOPASSWD for the user created in the users module."""
    root = _target_root()
    username = libcalamares.globalstorage.value("username") or ""
    if not username or not str(username).strip():
        libcalamares.utils.warning("marvinos-extras: passwordless sudo skipped (no username)")
        return
    username = str(username).strip()
    # Keep sudoers.d filename safe
    path = os.path.join(root, "etc/sudoers.d/marvinos-nopasswd")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    body = f"# Written by MarvinOS installer (passwordless-sudo)\n{username} ALL=(ALL:ALL) NOPASSWD:ALL\n"
    try:
        with open(path, "w", encoding="utf-8") as f:
            f.write(body)
        os.chmod(path, 0o440)
        libcalamares.utils.warning(f"marvinos-extras: passwordless sudo for {username}")
    except OSError as exc:
        libcalamares.utils.warning(f"marvinos-extras: sudoers write failed: {exc}")



def _ensure_apt_components(components: list[str]) -> None:
    """Ensure installed system's sources.list includes the given components."""
    root = _target_root()
    sources = os.path.join(root, "etc/apt/sources.list")
    sources_d = os.path.join(root, "etc/apt/sources.list.d")
    wanted = set(components)

    def bump_line(line: str) -> str:
        if not line.strip() or line.lstrip().startswith("#"):
            return line
        if "deb " not in line and not line.strip().startswith("deb"):
            return line
        parts = line.split()
        # deb [options] uri suite comp...
        try:
            deb_i = next(i for i, p in enumerate(parts) if p.startswith("deb"))
        except StopIteration:
            return line
        # find suite index: first token after uri that doesn't look like option
        rest = parts[deb_i + 1 :]
        if not rest:
            return line
        uri_i = 0
        if rest[0].startswith("["):
            # skip options
            while uri_i < len(rest) and not rest[uri_i].endswith("]"):
                uri_i += 1
            uri_i += 1
        if uri_i + 1 >= len(rest):
            return line
        suite_i = uri_i + 1
        comps = set(rest[suite_i + 1 :])
        if wanted <= comps:
            return line
        comps |= wanted
        new_rest = rest[: suite_i + 1] + sorted(comps)
        return " ".join(parts[: deb_i + 1] + new_rest) + ("\n" if line.endswith("\n") else "")

    files = []
    if os.path.isfile(sources):
        files.append(sources)
    if os.path.isdir(sources_d):
        for name in os.listdir(sources_d):
            if name.endswith(".list"):
                files.append(os.path.join(sources_d, name))

    for path in files:
        try:
            with open(path, encoding="utf-8") as f:
                lines = f.readlines()
            new_lines = [bump_line(L if L.endswith("\n") else L + "\n") for L in lines]
            if new_lines != lines:
                with open(path, "w", encoding="utf-8") as f:
                    f.writelines(new_lines)
                libcalamares.utils.warning(f"marvinos-extras: updated apt components in {path}")
        except OSError as exc:
            libcalamares.utils.warning(f"marvinos-extras: could not edit {path}: {exc}")


def _setup_flathub() -> None:
    root = _target_root()
    repo = os.path.join(root, "etc/flatpak/remotes.d/flathub.flatpakrepo")
    os.makedirs(os.path.join(root, "etc/flatpak/remotes.d"), exist_ok=True)
    if not os.path.isfile(repo):
        # Minimal remote descriptor; GPG pulled on first refresh if needed
        with open(repo, "w", encoding="utf-8") as f:
            f.write(
                "[Flatpak Repo]\n"
                "Title=Flathub\n"
                "Url=https://dl.flathub.org/repo/\n"
                "Homepage=https://flathub.org/\n"
                "Comment=Central repository of Flatpak applications\n"
            )
    # Register system remote inside target
    r = _in_target(
        [
            "flatpak",
            "remote-add",
            "--if-not-exists",
            "--system",
            "flathub",
            "https://dl.flathub.org/repo/flathub.flatpakrepo",
        ]
    )
    if r.returncode != 0:
        libcalamares.utils.warning(f"marvinos-extras: flatpak remote-add: {r.stderr[-300:]}")
    else:
        libcalamares.utils.warning("marvinos-extras: Flathub remote enabled")


def _setup_snap() -> None:
    # Ensure snapd seed / socket will start; seed refresh is first-boot
    r = _in_target(["systemctl", "enable", "snapd.socket"])
    if r.returncode != 0:
        # older unit names
        _in_target(["systemctl", "enable", "snapd"])
    libcalamares.utils.warning("marvinos-extras: snapd enabled")


def run():
    ids = _selected_ids()
    libcalamares.utils.debug(f"marvinos-extras: selected={sorted(ids)}")

    if "nonfree-firmware" in ids:
        _ensure_apt_components(["non-free-firmware", "contrib"])
        # microcode sometimes lives in non-free on older releases; on trixie it's non-free-firmware/contrib

    if "flathub" in ids:
        _setup_flathub()

    if "snap" in ids:
        _setup_snap()

    if "passwordless-sudo" in ids:
        _setup_passwordless_sudo()

    return None
