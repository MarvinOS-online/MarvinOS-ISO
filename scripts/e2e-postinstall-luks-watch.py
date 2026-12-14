#!/usr/bin/env python3
"""Watch post-install boots: unlock LUKS whenever prompted; stop at GDM login
once setup-completed path is done (or login screen with no setup splash)."""
from __future__ import annotations

import json
import socket
import subprocess
import time

QMP = "/var/run/qemu-server/100.qmp"
PW = "Abc12345"
TAG = "e2e_post"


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
        return ""
    time.sleep(0.35)
    subprocess.run(["convert", f"{path}.ppm", f"{path}.png"], check=False)
    r = subprocess.run(
        ["tesseract", f"{path}.png", "stdout", "-l", "eng", "--psm", "6"],
        capture_output=True,
        text=True,
    )
    t = " ".join((r.stdout or "").lower().split())
    print(f"{tag}: {t[:280]}", flush=True)
    return t


def unlock(s):
    print("LUKS_UNLOCK", flush=True)
    type_text(s, PW)
    key(s, "ret", pause=1.0)


def is_luks(t: str) -> bool:
    return any(x in t for x in ("please unlock disk", "unlock disk", "passphrase for", "luks-"))


def is_login(t: str) -> bool:
    if "unlock disk" in t or "please unlock" in t:
        return False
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
            t = shot(s, f"w{i}")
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
            unlock(s)
            unlocks += 1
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
            print(f"SETUP_PHASE unlocks={unlocks}", flush=True)
            login_stable = 0
            time.sleep(5)
            continue

        # GDM / user tile without unlock (EN + NO OCR from Welcome language flip)
        if is_login(t) or (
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
        ):
            login_stable += 1
            print(f"LOGIN_SCREEN stable={login_stable} unlocks={unlocks}", flush=True)
            if login_stable >= 3:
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
