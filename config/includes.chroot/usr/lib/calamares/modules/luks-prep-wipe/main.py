# SPDX-License-Identifier: GPL-3.0-or-later
# Optional full-disk random overwrite before LUKS formatting.
#
# IMPORTANT: Do not spawn Zenity/GUI from this exec-phase job. GUI dialogs as
# root under sudo/pkexec commonly abort the whole Calamares process right after
# the "disk will be changed" confirmation. Choice is made via:
#   - Extras packagechooser item id "luks-wipe"
#   - MARVINOS_LUKS_WIPE=wipe|skip
#   - /var/lib/marvinos/luks-wipe.pref (legacy / automation)
# Default: skip wipe (still LUKS-encrypt when the user chose encryption).
import os
import signal
import subprocess
import time

import libcalamares

pretty_name = "LUKS disk preparation (optional random wipe)"


def _disk_from_partition(dev: str) -> str:
    """Map /dev/nvme0n1p2 → /dev/nvme0n1, /dev/sda1 → /dev/sda."""
    if not dev.startswith("/dev/"):
        return dev
    try:
        out = subprocess.check_output(
            ["lsblk", "-no", "PKNAME", "-p", dev],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        if out:
            return out if out.startswith("/dev/") else f"/dev/{out}"
    except (subprocess.CalledProcessError, FileNotFoundError, OSError):
        pass

    base = os.path.basename(dev)
    if "nvme" in base or "mmcblk" in base:
        return "/dev/" + base.split("p")[0] if "p" in base else dev
    trimmed = base.rstrip("0123456789")
    if trimmed and trimmed != base:
        return f"/dev/{trimmed}"
    return dev


def _target_disk():
    gs = libcalamares.globalstorage
    partitions = gs.value("partitions") or []

    for p in partitions:
        if not isinstance(p, dict):
            continue
        mp = p.get("mountPoint") or p.get("mountpoint") or ""
        if mp == "/":
            dev = p.get("device") or p.get("deviceName") or ""
            if dev:
                return _disk_from_partition(str(dev))

    for p in partitions:
        if not isinstance(p, dict):
            continue
        if p.get("willBeFormatted") or p.get("luksMapperName") or p.get("passphrase"):
            dev = p.get("device") or p.get("deviceName") or ""
            if dev:
                return _disk_from_partition(str(dev))

    for key in ("bootLoader", "installDevice", "targetDevice"):
        val = gs.value(key)
        if isinstance(val, dict):
            inst = val.get("installPath") or val.get("device")
            if inst:
                return _disk_from_partition(str(inst))
        elif isinstance(val, str) and val.startswith("/dev/"):
            return _disk_from_partition(val)

    libcalamares.utils.warning("luks-prep-wipe: no target disk found in global storage")
    return None


def _encryption_selected() -> bool:
    partitions = libcalamares.globalstorage.value("partitions") or []
    for p in partitions:
        if not isinstance(p, dict):
            continue
        if p.get("luksMapperName") or p.get("passphrase") or p.get("encryptionPassphrase"):
            return True
        fs = str(p.get("fs") or p.get("fileSystem") or "").lower()
        if "luks" in fs:
            return True
    for key in ("luksPassphrase", "encryptionPassphrase"):
        if libcalamares.globalstorage.value(key):
            return True
    return False


def _ids_from_gs_value(val):
    ids = set()
    if isinstance(val, str) and val.strip():
        for part in val.split(","):
            part = part.strip()
            if part:
                ids.add(part)
    elif isinstance(val, (list, tuple)):
        for part in val:
            s = str(part).strip()
            if s:
                ids.add(s)
    return ids


def _want_wipe():
    preset = os.environ.get("MARVINOS_LUKS_WIPE", "").strip().lower()
    if preset in ("0", "no", "false", "skip", "never"):
        return False
    if preset in ("1", "yes", "true", "always", "wipe"):
        return True

    gs = libcalamares.globalstorage
    # Extras page (packagechooser) and legacy dedicated wipe page keys
    for key in (
        "packagechooser_packagechooser",
        "packagechooser",
        "packagechooser_luks-wipe",
        "packagechooser_packagechooser@luks-wipe",
    ):
        ids = _ids_from_gs_value(gs.value(key))
        if "luks-wipe" in ids or "wipe" in ids:
            return True

    pref = "/var/lib/marvinos/luks-wipe.pref"
    try:
        if os.path.isfile(pref):
            val = open(pref, encoding="utf-8").read().strip().lower()
            if val in ("0", "no", "skip"):
                return False
            if val in ("1", "yes", "wipe"):
                return True
    except OSError as exc:
        libcalamares.utils.warning("luks-prep-wipe: pref read failed: {}".format(exc))

    # Default: do not wipe (fast install; still encrypted if LUKS was chosen)
    return False


def _release_disk(disk: str) -> None:
    """Best-effort unmount/close anything on the target before overwriting."""
    try:
        children = subprocess.check_output(
            ["lsblk", "-nro", "NAME,TYPE,MOUNTPOINT", "-p", disk],
            text=True,
            stderr=subprocess.DEVNULL,
        ).splitlines()
    except (subprocess.CalledProcessError, FileNotFoundError, OSError):
        children = []

    mounts = []
    for line in children:
        parts = line.split(None, 2)
        if len(parts) >= 3 and parts[2].strip():
            mounts.append(parts[2].strip())
    for mp in sorted(mounts, key=len, reverse=True):
        subprocess.run(["umount", "-R", mp], check=False, capture_output=True)

    for line in children:
        parts = line.split()
        if len(parts) >= 2 and parts[1] == "crypt":
            subprocess.run(["cryptsetup", "close", parts[0]], check=False, capture_output=True)

    subprocess.run(["swapoff", "-a"], check=False, capture_output=True)


def _wipe_disk(disk: str) -> None:
    libcalamares.utils.warning(
        f"luks-prep-wipe: wiping {disk} with random data (no GUI; check journal/log for dd progress)"
    )
    _release_disk(disk)

    dd_cmd = [
        "dd",
        "if=/dev/urandom",
        f"of={disk}",
        "bs=16M",
        "status=progress",
        "conv=fsync",
    ]

    # Headless dd — never attach Zenity here (aborts Calamares under sudo/Wayland).
    dd = subprocess.Popen(
        dd_cmd,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
        preexec_fn=os.setsid,
    )
    try:
        # Stream progress lines into Calamares log occasionally
        assert dd.stderr is not None
        last = time.time()
        while dd.poll() is None:
            line = dd.stderr.readline()
            if line and (time.time() - last) > 5:
                libcalamares.utils.warning(f"luks-prep-wipe: {line.strip()[-200:]}")
                last = time.time()
            elif not line:
                time.sleep(0.5)
    except Exception as exc:  # noqa: BLE001 — never fail the install on wipe I/O
        libcalamares.utils.warning(f"luks-prep-wipe: progress read error: {exc}")
        try:
            os.killpg(os.getpgid(dd.pid), signal.SIGTERM)
        except ProcessLookupError:
            pass
    code = dd.wait()
    if code not in (0, 1):
        err = ""
        try:
            if dd.stderr:
                err = dd.stderr.read()[-400:]
        except OSError:
            pass
        libcalamares.utils.warning(f"luks-prep-wipe: dd exited {code}: {err}")


def run():
    # Absolute rule: this job must never raise — a raise aborts Calamares with no UI.
    try:
        libcalamares.utils.debug("luks-prep-wipe: start")

        if not _encryption_selected():
            libcalamares.utils.debug("luks-prep-wipe: encryption not selected; nothing to do")
            return None

        if not _want_wipe():
            libcalamares.utils.debug(
                "luks-prep-wipe: skipping random wipe "
                "(tick 'Random-wipe disk' on Extras, or set MARVINOS_LUKS_WIPE=wipe)"
            )
            return None

        disk = _target_disk()
        if not disk or not os.path.exists(disk):
            libcalamares.utils.warning(
                f"luks-prep-wipe: could not resolve target disk ({disk}); skipping wipe"
            )
            return None

        _wipe_disk(disk)
        return None
    except Exception as exc:  # noqa: BLE001
        libcalamares.utils.warning(f"luks-prep-wipe: swallowed error, continuing install: {exc}")
        return None
