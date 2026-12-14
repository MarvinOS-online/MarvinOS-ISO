# SPDX-License-Identifier: GPL-3.0-or-later
# Ensure unpackfs can find the live squashfs (path varies by boot media).
from __future__ import annotations

import os

import libcalamares

pretty_name = "Locate live filesystem image"

CANONICAL = "/run/live/medium/live/filesystem.squashfs"
CANDIDATES = (
    CANONICAL,
    "/lib/live/mount/medium/live/filesystem.squashfs",
    "/run/live/rootfs/filesystem.squashfs",
    "/lib/live/mount/rootfs/filesystem.squashfs",
    "/cdrom/live/filesystem.squashfs",
    "/run/live/medium/live/filesystem.squashfs",
)


def run():
    try:
        if os.path.isfile(CANONICAL) or os.path.islink(CANONICAL):
            libcalamares.utils.debug(f"find-squashfs: already present at {CANONICAL}")
            return None

        found = None
        for path in CANDIDATES:
            if path == CANONICAL:
                continue
            if os.path.isfile(path):
                found = path
                break

        if not found:
            # Last resort: search common live mount roots
            for root in ("/run/live", "/lib/live/mount", "/cdrom"):
                if not os.path.isdir(root):
                    continue
                for dirpath, _dirnames, filenames in os.walk(root):
                    if "filesystem.squashfs" in filenames:
                        found = os.path.join(dirpath, "filesystem.squashfs")
                        break
                if found:
                    break

        if not found:
            libcalamares.utils.warning(
                "find-squashfs: filesystem.squashfs not found; unpackfs may fail"
            )
            return None

        os.makedirs(os.path.dirname(CANONICAL), exist_ok=True)
        if os.path.lexists(CANONICAL):
            try:
                os.unlink(CANONICAL)
            except OSError:
                pass
        os.symlink(found, CANONICAL)
        libcalamares.utils.warning(f"find-squashfs: linked {found} → {CANONICAL}")
        return None
    except Exception as exc:  # noqa: BLE001 — never abort install here
        libcalamares.utils.warning(f"find-squashfs: swallowed error: {exc}")
        return None
