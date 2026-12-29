#!/usr/bin/env python3
"""Watch post-install boots: unlock LUKS whenever prompted; stop at GDM login
(or headless getty) once setup-completed path is done."""
from __future__ import annotations

import json
import os
import shutil
import socket
import subprocess
import time
from pathlib import Path

_E2E_VMID = (os.environ.get("E2E_VMID") or "100").strip()
QMP = os.environ.get("E2E_QMP") or f"/var/run/qemu-server/{_E2E_VMID}.qmp"
PW = "M4rvinOS9Test42"
MOK_PW = "MarvinOS"
TAG = "e2e_post"
PROFILE = (os.environ.get("E2E_PROFILE") or "desktop").strip().lower()
SHOT_DIR = Path(os.environ.get("E2E_SHOT_DIR", "")) if os.environ.get("E2E_SHOT_DIR") else None
NO_LUKS = (os.environ.get("E2E_NO_LUKS") or "").strip().lower() in ("1", "true", "yes")


def save_phase(png: str, name: str, overwrite: bool = False) -> None:
    if not SHOT_DIR:
        return
    try:
        SHOT_DIR.mkdir(parents=True, exist_ok=True)
        dst = SHOT_DIR / name
        if (overwrite or not dst.exists()) and Path(png).is_file():
            shutil.copy2(png, dst)
            print(f"SAVED_SHOT {dst}", flush=True)
    except Exception as e:
        print(f"SAVE_SHOT_ERR {name}: {e}", flush=True)


def connect():
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(QMP)
    s.settimeout(25)
    s.recv(4096)
    s.sendall(b'{"execute":"qmp_capabilities"}\n')
    s.recv(4096)
    return s


def reconnect(s):
    try:
        s.close()
    except Exception:
        pass
    time.sleep(1)
    return connect()


def qmp(s, cmd, args=None):
    msg = {"execute": cmd}
    if args is not None:
        msg["arguments"] = args
    s.sendall((json.dumps(msg) + "\n").encode())
    buf = b""
    while True:
        chunk = s.recv(65536)
        if not chunk:
            break
        buf += chunk
        if b"\n" in buf:
            for line in buf.split(b"\n"):
                if not line.strip():
                    continue
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                if "return" in obj or "error" in obj:
                    return obj
            buf = b""
    return {}


def key(s, *codes, pause=0.08):
    qmp(s, "send-key", {"keys": [{"type": "qcode", "data": x} for x in codes]})
    time.sleep(pause)


def type_text(s, text):
    for ch in text:
        if ch.isupper():
            key(s, "shift", ch.lower(), pause=0.06)
        else:
            key(s, ch, pause=0.06)


def shot(s, tag):
    path = f"/tmp/{TAG}_{tag}"
    try:
        qmp(s, "screendump", {"filename": f"{path}.ppm"})
    except Exception:
        return "", ""
    time.sleep(0.35)
    subprocess.run(["convert", f"{path}.ppm", f"{path}.png"], check=False)
    r = subprocess.run(
        ["tesseract", f"{path}.png", "stdout", "-l", "eng", "--psm", "6"],
        capture_output=True,
        text=True,
    )
    t = " ".join((r.stdout or "").lower().split())
    print(f"{tag}: {t[:280]}", flush=True)
    return t, f"{path}.png"


def unlock(s):
    print("LUKS_UNLOCK", flush=True)
    type_text(s, PW)
    key(s, "ret", pause=1.0)


def ppm_blue_ratio(ppm_path: str) -> float:
    """MokManager is a mostly-blue text screen; sample the QMP PPM."""
    try:
        with open(ppm_path, "rb") as f:
            magic = f.readline()
            if not magic.startswith(b"P6"):
                return 0.0
            line = f.readline()
            while line.startswith(b"#") or not line.strip():
                line = f.readline()
            parts = line.split()
            while len(parts) < 2:
                parts += f.readline().split()
            width, height = int(parts[0]), int(parts[1])
            maxline = f.readline()
            while maxline.startswith(b"#") or not maxline.strip():
                maxline = f.readline()
            data = f.read()
        if width <= 0 or height <= 0 or len(data) < width * height * 3:
            return 0.0
        step = max(1, (width * height) // 4000)
        blue = 0
        total = 0
        pix = width * height
        for i in range(0, pix, step):
            off = i * 3
            r, g, b = data[off], data[off + 1], data[off + 2]
            total += 1
            if b > 80 and b > r + 20 and b > g + 10:
                blue += 1
        return blue / total if total else 0.0
    except Exception:
        return 0.0


def is_mok_password_hold(t: str) -> bool:
    """Pre-reboot splash/dialog that shows the enroll password. Not MokManager."""
    return any(
        x in t
        for x in (
            "mokmanager password",
            "mok password",
            "keep showing password",
            "click reboot",
            "confirm reboot",
            "will not reboot until",
            "type reboot and press enter",
            "press enter to reboot",
            "write that password down",
            "marvinos secure boot",
        )
    )


def is_mok_text(t: str) -> bool:
    if is_mok_password_hold(t):
        return False
    return any(
        x in t
        for x in (
            "mok management",
            "perform mok",
            "enroll mok",
            "enroll the key",
            "shim uefi",
            "mokmanager",
            "press any key to perform",
            "the following keys",
        )
    )


def confirm_mok_reboot(s, t: str) -> None:
    """MOK password is on screen; confirm Reboot so the guest can continue."""
    print("MOK_REBOOT_CONFIRM", flush=True)
    if "type reboot" in t or "confirm reboot:" in t:
        type_text(s, "reboot")
        key(s, "ret", pause=1.0)
        return
    # Cleared MOK text screen, or the older Reboot button: Enter continues.
    key(s, "ret", pause=1.0)


def enroll_mok(s) -> bool:
    """Walk Shim MokManager: any key → Enroll MOK → Continue → Yes → password → Reboot.

    The first menu defaults to Continue boot. Never press Enter until the
    highlight has been moved, and never treat a blank blue frame as success.
    """
    print("MOK_ENROLL_START", flush=True)
    # One key opens the menu. Extra Enters select Continue boot and drop the key.
    key(s, "ret", pause=0.8)
    deadline = time.time() + 90
    stage = "menu"
    while time.time() < deadline:
        t, png = shot(s, "mok")
        save_phase(png, "18_mok_manager.png", overwrite=True)
        # Tesseract often splits MokManager words ("cont inue boot").
        tl = " ".join(t.replace("cont inue", "continue").split())
        if is_luks(tl) or "gnu grub" in tl or is_login(tl) or is_setup_splash(tl):
            print("MOK_LEFT_MANAGER", flush=True)
            return False
        if "press any key" in tl or "booting in" in tl:
            print("MOK_ANY_KEY", flush=True)
            key(s, "ret", pause=0.8)
            continue
        if stage == "menu" and "enroll mok" in tl and "continue boot" in tl:
            print("MOK_MENU_ENROLL", flush=True)
            key(s, "down", pause=0.35)
            key(s, "ret", pause=0.8)
            stage = "view"
            continue
        if stage == "view" and ("view key" in tl or "continue" in tl):
            print("MOK_CONTINUE", flush=True)
            key(s, "down", pause=0.35)
            key(s, "ret", pause=0.8)
            stage = "yes"
            continue
        if stage == "yes" and ("enroll the key" in tl or "yes" in tl or "no" in tl):
            print("MOK_YES", flush=True)
            # Default highlight is No; Yes is the row below.
            key(s, "down", pause=0.3)
            key(s, "ret", pause=0.8)
            stage = "password"
            continue
        # Tesseract often misses the low-contrast "Password:" box on the blue
        # MokManager screen even though the title still reads "Enroll the key(s)?".
        if stage == "password" and (
            "password" in tl or "enroll the key" in tl or "password:" in tl
        ):
            print("MOK_PASSWORD", flush=True)
            type_text(s, MOK_PW)
            key(s, "ret", pause=1.0)
            stage = "reboot"
            continue
        if stage == "reboot" and (
            "reboot" in tl or "perform mok management" in tl
        ) and "enroll mok" not in tl:
            print("MOK_REBOOT", flush=True)
            key(s, "ret", pause=1.5)
            print("MOK_ENROLL_DONE", flush=True)
            return True
        time.sleep(0.6)
    print("MOK_ENROLL_TIMEOUT", flush=True)
    return False


def is_luks(t: str) -> bool:
    # Require a real unlock prompt. Do NOT match bare "luks-<uuid>" — that also
    # appears in "cryptsetup: luks-…: set up successfully" and caused password spam.
    if "set up successfully" in t:
        return False
    return any(
        x in t
        for x in (
            "please unlock disk",
            "unlock disk",
            "passphrase for",
            "type luks passphrase",
        )
    )


def is_headless_ready(t: str) -> bool:
    """Console getty / multi-user after setup (no GDM)."""
    if "unlock disk" in t or "please unlock" in t:
        return False
    # Still mid-setup / reboot messaging — not ready yet
    if any(
        x in t
        for x in (
            "first reboot",
            "second reboot",
            "third reboot",
            "holding login",
            "keep install media",
            "safe to remove install media",
            "models ready",
            "installing nvidia",
            "finishing setup",
            "auto-setup",
            "still working",
            "headless auto-setup",
            "marvinos:",
        )
    ):
        return False
    # Must look like a getty, not GNOME Activities / GDM
    if "type to search" in t or "not listed" in t:
        return False
    # Debian/MarvinOS getty: "hostname login:" or bare "login:"
    if "login:" in t:
        return True
    if "marvinos login" in t:
        return True
    return False


def is_login(t: str) -> bool:
    if "unlock disk" in t or "please unlock" in t:
        return False
    # "MokManager password: MarvinOS" OCRs with both "password" and "marvin".
    if is_mok_password_hold(t) or is_mok_text(t):
        return False
    if PROFILE == "headless":
        return is_headless_ready(t)
    listed = any(
        x in t
        for x in (
            "not listed",
            "ikke pa listen",
            "ikke på listen",
            "nicht aufgelistet",
        )
    )
    # GNOME 48 GDM often OCRs as user tile + "password" without "Not listed?"
    # With MarvinOS wallpaper OCR may miss "password" and only see user + "marvinos 0.1".
    gdm = (
        ("password" in t and "marvin" in t)
        or ("password" in t and "debian" in t and "connection failed" in t)
        or ("marvin" in t and "marvinos" in t and "0.1" in t and "holding login" not in t
            and "first reboot" not in t and "second reboot" not in t)
    )
    return listed or gdm


def is_setup_splash(t: str) -> bool:
    return any(
        x in t
        for x in (
            "marvinos setup",
            "holding login",
            "first reboot",
            "second reboot",
            "configuring",
            "nvidia",
            "wait for setup",
            "auto-setup",
            "still working",
            "headless auto-setup",
            "finishing setup",
            "models ready",
        )
    )


def main():
    s = connect()
    unlocks = 0
    last_fp = ""
    same = 0
    login_stable = 0
    mok_pending = False
    mok_done = False
    mok_pending_since = 0.0

    for i in range(2400):  # ~60 min at mixed 1–5s polls
        try:
            t, png = shot(s, f"w{i}")
        except Exception as e:
            print(f"shot_err {e}", flush=True)
            s = reconnect(s)
            continue

        ppm = png.replace(".png", ".ppm") if png else ""
        blue = ppm_blue_ratio(ppm) if ppm else 0.0
        plymouthish = (
            is_setup_splash(t)
            or "mok password" in t
            or "marvinos setup" in t
            or "holding login" in t
        )
        # Pre-reboot password prompt: wait-until-click. Confirm Reboot so e2e
        # can continue; a human still has to click on a real install.
        if (not mok_done) and is_mok_password_hold(t):
            save_phase(png, "17_mok_password.png", overwrite=True)
            mok_pending = True
            if mok_pending_since <= 0:
                mok_pending_since = time.time()
            confirm_mok_reboot(s, t)
            time.sleep(2)
            continue
        # Do not treat the pre-reboot MOK password splash as MokManager.
        if (not mok_done) and (
            is_mok_text(t)
            or (
                mok_pending
                and blue > 0.35
                and not plymouthish
                and not is_mok_password_hold(t)
                and not is_luks(t)
                and not is_login(t)
            )
        ):
            save_phase(png, "18_mok_seen.png", overwrite=True)
            mok_done = enroll_mok(s)
            mok_pending = not mok_done
            login_stable = 0
            time.sleep(2)
            continue
        if is_mok_password_hold(t) or (
            is_setup_splash(t) and ("mok" in t or "nvidia" in t)
        ):
            if not mok_done:
                mok_pending = True
                if mok_pending_since <= 0:
                    mok_pending_since = time.time()
        # NVIDIA DKMS + MOK password wait-until-click can exceed several minutes.
        if mok_pending and mok_pending_since and (time.time() - mok_pending_since) > 900:
            mok_pending = False

        fp = t[:120]
        if fp == last_fp:
            same += 1
        else:
            same = 0
            last_fp = fp

        if is_luks(t):
            if NO_LUKS:
                save_phase(png, "16_FALSE_LUKS_SPLASH_FAIL.png", overwrite=True)
                print("FALSE_LUKS_SPLASH", flush=True)
                raise SystemExit(19)
            unlocks += 1
            save_phase(png, f"16_luks_unlock_boot{unlocks}.png")
            unlock(s)
            time.sleep(3)
            login_stable = 0
            continue

        # Live installer GRUB after a reset — do NOT Enter (re-boots DVD).
        # Esc to OVMF and pick Hard Disk (first entry) instead.
        if "marvinos installer" in t and (
            "enter: boot" in t or "fail-safe" in t or "utilities" in t
        ):
            print("LIVE_GRUB_REDIRECT_TO_DISK", flush=True)
            qmp(s, "system_reset")
            time.sleep(5)
            s = reconnect(s)
            time.sleep(3)
            key(s, "esc", pause=1.3)
            # Hard Disk is first — Enter with no Down
            key(s, "ret", pause=2.0)
            continue

        # Installed-OS GRUB menu
        if "gnu grub" in t and "marvinos installer" not in t:
            save_phase(png, "15_installed_grub.png")
            print("GRUB_ENTER", flush=True)
            key(s, "ret", pause=1.0)
            continue

        # OVMF boot menu only — do not match kernel dmesg "dud-rom" / "cd-rom"
        if "please select boot device" in t:
            print("OVMF_DISK", flush=True)
            # Prefer Hard Disk (first entry). Do not Down toward DVD.
            key(s, "ret", pause=1.0)
            continue

        if is_setup_splash(t):
            if unlocks <= 1:
                save_phase(png, "17_first_reboot_setup_nvidia.png")
            elif unlocks == 2:
                save_phase(png, "19_second_reboot_setup_models.png")
            else:
                save_phase(png, f"20_setup_boot{unlocks}.png")
            print(f"SETUP_PHASE unlocks={unlocks}", flush=True)
            login_stable = 0
            time.sleep(5)
            continue

        # GDM / user tile (desktop) or getty (headless). Do not treat GDM as
        # headless-ready — that hid install-profile bugs in e2e.
        ready = False
        if PROFILE == "headless":
            ready = is_headless_ready(t)
            # Explicit fail signal if GDM appears during a headless run
            if (
                any(
                    x in t
                    for x in (
                        "not listed",
                        "ikke pa listen",
                        "type to search",
                        "connection failed",
                    )
                )
                or ("marvin" in t and "marvinos" in t and "0.1" in t and "login:" not in t)
            ) and "unlock" not in t and "first reboot" not in t and "second reboot" not in t:
                save_phase(png, "21_HEADLESS_GOT_GDM_FAIL.png", overwrite=True)
                print("HEADLESS_GOT_GDM_FAIL", flush=True)
                raise SystemExit(17)
        else:
            ready = is_login(t) or (
                any(
                    x in t
                    for x in (
                        "not listed",
                        "ikke pa listen",
                        "ikke på listen",
                        "nicht aufgelistet",
                    )
                )
                and "unlock" not in t
            )
        if ready:
            login_stable += 1
            kind = "HEADLESS_CONSOLE" if PROFILE == "headless" else "LOGIN_SCREEN"
            print(f"{kind} stable={login_stable} unlocks={unlocks}", flush=True)
            # On headless, getty@tty1 can appear in parallel with auto-setup on
            # 1st/2nd reboot. Require 3rd reboot (unlocks>=3) for fast exit, or
            # 30 consecutive clean frames (~2.5 min) if a CPU-only machine finishes
            # in fewer boots.
            need_stable = 3 if (PROFILE != "headless" or unlocks >= 3) else 30
            if login_stable >= need_stable:
                save_phase(png, "21_final_login.png", overwrite=True)
                print("READY_FOR_USER", flush=True)
                return
        else:
            if "type to search" in t and "unlock" not in t and unlocks >= 1:
                # desktop already? unlikely during setup hold
                pass
            login_stable = 0

        # Stuck on identical non-luks frame > 90s → reconnect
        stuck_need = 90 if mok_pending else 18
        if same >= stuck_need:
            print("STUCK_RECONNECT", flush=True)
            s = reconnect(s)
            same = 0

        time.sleep(1.0 if mok_pending else 5)

    raise SystemExit("postinstall timeout")


if __name__ == "__main__":
    main()
