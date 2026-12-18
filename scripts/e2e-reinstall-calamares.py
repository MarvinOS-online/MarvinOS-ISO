#!/usr/bin/env python3
"""Drive Calamares Install MarvinOS on the live desktop (keyboard-first)."""
from __future__ import annotations

import json
import socket
import subprocess
import time
from pathlib import Path

QMP = "/var/run/qemu-server/100.qmp"
PW = "M4rvinOS9Test42"
USER = "Marvin"
TAG = "e2e_cal"


def connect() -> socket.socket:
    for _ in range(40):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(QMP)
            s.settimeout(25)
            s.recv(4096)
            s.sendall(b'{"execute":"qmp_capabilities"}\n')
            s.recv(4096)
            return s
        except Exception:
            time.sleep(1)
    raise SystemExit("no qmp")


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


def key(s, *codes, pause=0.12):
    qmp(s, "send-key", {"keys": [{"type": "qcode", "data": x} for x in codes]})
    time.sleep(pause)


def type_text(s, text: str):
    shiftmap = {
        "_": "minus",
        ":": "semicolon",
        '"': "apostrophe",
        "!": "1",
        "@": "2",
        "#": "3",
        "$": "4",
        "%": "5",
        "^": "6",
        "&": "7",
        "*": "8",
        "(": "9",
        ")": "0",
        "+": "equal",
        "?": "slash",
        "<": "comma",
        ">": "dot",
    }
    keymap = {
        " ": "spc",
        "-": "minus",
        "/": "slash",
        ".": "dot",
        "=": "equal",
        ";": "semicolon",
        "'": "apostrophe",
        ",": "comma",
    }
    for ch in text:
        if ch in keymap:
            key(s, keymap[ch], pause=0.05)
        elif ch in shiftmap:
            key(s, "shift", shiftmap[ch], pause=0.05)
        elif ch.isupper():
            key(s, "shift", ch.lower(), pause=0.05)
        else:
            # Never send a bare space qcode — use spc (Activities search bug).
            key(s, ch.lower() if ch != " " else "spc", pause=0.05)


def abs_click(s, x: int, y: int, w=1280, h=800):
    # QMP abs input 0..32767
    ax = int(x * 32767 / max(w - 1, 1))
    ay = int(y * 32767 / max(h - 1, 1))
    qmp(
        s,
        "input-send-event",
        {
            "events": [
                {"type": "abs", "data": {"axis": "x", "value": ax}},
                {"type": "abs", "data": {"axis": "y", "value": ay}},
            ]
        },
    )
    time.sleep(0.05)
    qmp(
        s,
        "input-send-event",
        {
            "events": [
                {"type": "btn", "data": {"button": "left", "down": True}},
            ]
        },
    )
    time.sleep(0.05)
    qmp(
        s,
        "input-send-event",
        {
            "events": [
                {"type": "btn", "data": {"button": "left", "down": False}},
            ]
        },
    )
    time.sleep(0.2)


def shot_ocr(s, tag: str) -> str:
    path = f"/tmp/{TAG}_{tag}"
    qmp(s, "screendump", {"filename": f"{path}.ppm"})
    time.sleep(0.3)
    subprocess.run(["convert", f"{path}.ppm", f"{path}.png"], check=False)
    r = subprocess.run(
        ["tesseract", f"{path}.png", "stdout", "-l", "eng", "--psm", "6"],
        capture_output=True,
        text=True,
    )
    t = " ".join((r.stdout or "").lower().split())
    print(f"{tag}: {t[:280]}", flush=True)
    return t


def focus_title(s):
    abs_click(s, 640, 95)


def alt_n(s):
    key(s, "alt", "n", pause=0.8)


def main() -> None:
    s = connect()
    t = shot_ocr(s, "start")

    already = any(
        x in t
        for x in (
            "welcome to the calamares",
            "marvinos installer",
            "calamares installer for marvinos",
        )
    )
    if not already:
        # Launch Install MarvinOS
        key(s, "esc", pause=0.4)
        key(s, "meta_l", pause=1.0)
        type_text(s, "Install MarvinOS")
        time.sleep(0.8)
        key(s, "ret", pause=3.0)
        t = shot_ocr(s, "cal0")
        for i in range(40):
            if any(
                x in t
                for x in ("welcome", "calamares", "american english", "marvinos installer")
            ):
                break
            time.sleep(2)
            t = shot_ocr(s, f"calw{i}")
        else:
            raise SystemExit("calamares not up")
    else:
        print("CALAMARES_ALREADY_UP", flush=True)
        if "type to search" in t:
            key(s, "esc", pause=0.5)
            t = shot_ocr(s, "cal0")

    # Welcome → Alt+N
    if "type to search" in t:
        key(s, "esc", pause=0.5)
    focus_title(s)
    alt_n(s)
    time.sleep(1.5)
    t = shot_ocr(s, "lic0")

    # License — four required accepts (AGPL, AS-IS, NVIDIA Driver, CUDA/cuDNN).
    # Proven: title-bar → Tab → Space ×4 (abs-clicks on red outlines often miss).
    for i in range(16):
        if any(
            x in t
            for x in (
                "nvidia",
                "license",
                "eula",
                "cuda",
                "agpl",
                "as-is",
                "as is",
                "software license",
                "i accept the terms",
                "lisens",
            )
        ) and "welcome to the calamares" not in t:
            print("LICENSE_PAGE", flush=True)
            key(s, "esc", pause=0.3)
            focus_title(s)
            for _ in range(4):
                key(s, "tab", pause=0.15)
                key(s, "spc", pause=0.25)
            # Optional fifth (third-party notices) — leave unchecked
            focus_title(s)
            alt_n(s)
            time.sleep(1.5)
            t = shot_ocr(s, f"licn{i}")
            if any(
                x in t
                for x in (
                    "location",
                    "region",
                    "timezone",
                    "system locale",
                    "plassering",
                    "zone:",
                )
            ):
                break
            continue
        # Still Welcome (OCR can show sidebar "lisens") — advance once
        if "welcome to the calamares" in t:
            focus_title(s)
            alt_n(s)
            time.sleep(1.2)
            t = shot_ocr(s, f"wel2_{i}")
            continue
        break

    # Location: Esc then Alt+N (no title click)
    key(s, "esc", pause=0.5)
    alt_n(s)
    time.sleep(1.5)
    t = shot_ocr(s, "kbd0")

    # Keyboard
    focus_title(s)
    alt_n(s)
    time.sleep(2.0)
    t = shot_ocr(s, "part0")

    # Partitions: fill LUKS passphrases
    for _ in range(5):
        if "passphrase" in t or "encrypt" in t or "erase" in t or "luks" in t:
            break
        time.sleep(1)
        t = shot_ocr(s, "partw")

    abs_click(s, 520, 602)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    abs_click(s, 780, 602)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    time.sleep(0.5)
    # Show to verify (optional)
    focus_title(s)
    alt_n(s)
    time.sleep(2.0)
    t = shot_ocr(s, "users0")

    # Users page
    for _ in range(8):
        if "full name" in t or "your name" in t or "login name" in t or "users" in t:
            break
        # maybe still partitions (Neste disabled)
        if "passphrase" in t or "do not match" in t:
            abs_click(s, 520, 602)
            key(s, "ctrl", "a", pause=0.1)
            key(s, "backspace", pause=0.1)
            type_text(s, PW)
            key(s, "tab", pause=0.2)
            key(s, "ctrl", "a", pause=0.1)
            key(s, "backspace", pause=0.1)
            type_text(s, PW)
            focus_title(s)
            alt_n(s)
            time.sleep(2)
        t = shot_ocr(s, "usersw")

    abs_click(s, 520, 187)
    type_text(s, USER)
    time.sleep(0.3)
    # Reuse user password as root (hides root fields; validate y≈563)
    abs_click(s, 318, 488)
    time.sleep(0.3)
    # passwords: click left field, type, Tab, type again
    abs_click(s, 500, 428)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    key(s, "tab", pause=0.25)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    # Uncheck validate password quality
    abs_click(s, 305, 563)
    time.sleep(0.3)
    # Focus name then title then Next
    abs_click(s, 520, 187)
    focus_title(s)
    alt_n(s)
    time.sleep(2.0)
    t = shot_ocr(s, "extras0")

    # Extras — check OpenSSH (2nd box; default off) for guest SSH verify
    focus_title(s)
    for _ in range(2):
        key(s, "tab", pause=0.15)
    key(s, "spc", pause=0.25)
    focus_title(s)
    alt_n(s)
    time.sleep(2.0)
    t = shot_ocr(s, "sum0")

    # Summary → Install
    for _ in range(10):
        if any(x in t for x in ("summary", "ready to install", "overview", "install now")):
            break
        if "extras" in t or "package" in t:
            focus_title(s)
            alt_n(s)
            time.sleep(1.5)
        t = shot_ocr(s, "sumw")

    focus_title(s)
    key(s, "alt", "i", pause=1.0)
    time.sleep(1.0)
    t = shot_ocr(s, "confirm0")
    # Install Now dialog
    key(s, "spc", pause=1.0)
    key(s, "ret", pause=1.0)
    time.sleep(2.0)
    t = shot_ocr(s, "inst_check")
    # Do not trust sidebar "install" alone — require progress UI or leave summary.
    still_wizard = any(
        x in t
        for x in ("erase disk", "passphrase", "full name", "welcome to the calamares", "license agreement")
    )
    if still_wizard:
        print("INSTALL_NOT_STARTED", flush=True)
        raise SystemExit(5)
    print("INSTALL_STARTED", flush=True)

    # Wait for finished page (offline bundle copy can take a long time)
    for i in range(900):
        time.sleep(10)
        t = shot_ocr(s, f"inst{i}")
        if any(
            x in t
            for x in ("all done", "installation complete", "restart now")
        ) or ("finished" in t and "partition" not in t and "erase" not in t):
            print("INSTALL_DONE", flush=True)
            Path("/tmp/E2E_INSTALL_OK").write_text(t[:800])
            # Restart
            focus_title(s)
            # Prefer Restart Now button via Alt+R or Tab/Space; try Enter
            key(s, "alt", "r", pause=1.0)
            key(s, "ret", pause=1.0)
            s.close()
            return
        if "failed" in t and "install" in t:
            print("INSTALL_FAIL", flush=True)
            raise SystemExit(6)
    raise SystemExit("install timeout")


if __name__ == "__main__":
    main()
