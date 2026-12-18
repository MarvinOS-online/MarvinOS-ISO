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

QMP = "/var/run/qemu-server/100.qmp"
PW = "M4rvinOS9Test42"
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

    for i in range(720):  # up to ~60 min at 5s
        try:
            t, png = shot(s, f"w{i}")
        except Exception as e:
            print(f"shot_err {e}", flush=True)
            s = reconnect(s)
            continue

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
        if same >= 18:
            print("STUCK_RECONNECT", flush=True)
            s = reconnect(s)
            same = 0

        time.sleep(5)

    raise SystemExit("postinstall timeout")


if __name__ == "__main__":
    main()
