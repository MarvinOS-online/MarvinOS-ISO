#!/usr/bin/env python3
"""Finish Calamares from Users page through install + wait for Restart."""
from __future__ import annotations

import json
import socket
import subprocess
import time

QMP = "/var/run/qemu-server/100.qmp"
PW = "M4rvinOS9Test42"
TAG = "e2e_fu"


def connect():
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(QMP)
    s.settimeout(25)
    s.recv(4096)
    s.sendall(b'{"execute":"qmp_capabilities"}\n')
    s.recv(4096)
    return s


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


def type_text(s, text):
    for ch in text:
        if ch == " ":
            key(s, "spc", pause=0.05)
        elif ch.isupper():
            key(s, "shift", ch.lower(), pause=0.05)
        else:
            key(s, ch, pause=0.05)


def abs_click(s, x, y, w=1280, h=800):
    ax = int(round(x * 32767 / (w - 1)))
    ay = int(round(y * 32767 / (h - 1)))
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
    time.sleep(0.08)
    qmp(s, "input-send-event", {"events": [{"type": "btn", "data": {"button": "left", "down": True}}]})
    time.sleep(0.08)
    qmp(s, "input-send-event", {"events": [{"type": "btn", "data": {"button": "left", "down": False}}]})
    time.sleep(0.25)


def shot(s, tag):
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
    print(f"{tag}: {t[:300]}", flush=True)
    return t


def main():
    s = connect()
    key(s, "esc", pause=0.3)
    t = shot(s, "start")

    # Check "Reuse user password as root password" ~ (318,488) per skill
    abs_click(s, 318, 488)
    time.sleep(0.4)
    t = shot(s, "reuse")

    # Fill password + confirm (y≈428 when reuse checked / root hidden)
    abs_click(s, 500, 428)
    key(s, "ctrl", "a")
    key(s, "backspace")
    type_text(s, PW)
    key(s, "tab", pause=0.3)
    key(s, "ctrl", "a")
    key(s, "backspace")
    type_text(s, PW)
    time.sleep(0.4)

    # Uncheck validate — y≈563 when reuse checked
    abs_click(s, 305, 563)
    time.sleep(0.3)
    # Blur via name field
    abs_click(s, 520, 187)
    abs_click(s, 640, 95)
    key(s, "alt", "n", pause=1.5)
    t = shot(s, "after_users")

    for _ in range(8):
        if any(x in t for x in ("optional extras", "flathub", "firmware", "random", "wipe", "snap")):
            break
        if any(x in t for x in ("full name", "what is your name", "login name", "password")):
            # still users — retry passwords / validate
            abs_click(s, 318, 488)
            abs_click(s, 500, 428)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, PW)
            key(s, "tab", pause=0.3)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, PW)
            abs_click(s, 305, 563)
            abs_click(s, 520, 187)
            abs_click(s, 640, 95)
            key(s, "alt", "n", pause=1.5)
        t = shot(s, "users_retry")

    # Extras — check OpenSSH (2nd checkbox; default off) for guest SSH verify
    print("EXTRAS", flush=True)
    abs_click(s, 640, 95)
    for _ in range(2):
        key(s, "tab", pause=0.15)
    key(s, "spc", pause=0.25)
    abs_click(s, 640, 95)
    key(s, "alt", "n", pause=1.5)
    t = shot(s, "sum")

    for _ in range(10):
        if any(x in t for x in ("this is an overview", "ready to install", "oppsummering", "overview")):
            break
        if "extra" in t or "wipe" in t or "flathub" in t:
            abs_click(s, 640, 95)
            key(s, "alt", "n", pause=1.2)
        t = shot(s, "sumw")

    print("SUMMARY_INSTALL", flush=True)
    abs_click(s, 640, 95)
    key(s, "alt", "i", pause=1.0)
    time.sleep(1.0)
    t = shot(s, "confirm")
    key(s, "spc", pause=1.0)
    key(s, "ret", pause=1.0)
    time.sleep(3.0)
    t = shot(s, "inst")

    wizard = any(
        x in t
        for x in (
            "erase disk",
            "encrypt system",
            "passphrase",
            "what is your name",
            "full name",
            "license agreement",
            "welcome to the calamares",
            "optional extras",
            "this is an overview",
        )
    )
    if wizard:
        print("INSTALL_NOT_STARTED", flush=True)
        raise SystemExit(5)
    print("INSTALL_STARTED", flush=True)

    for i in range(900):
        time.sleep(10)
        t = shot(s, f"p{i}")
        if any(
            x in t for x in ("all done", "installation complete", "restart now", "ferdig", "omstart")
        ) or ("finished" in t and "partition" not in t and "erase" not in t):
            print("INSTALL_DONE", flush=True)
            abs_click(s, 640, 95)
            key(s, "alt", "r", pause=1.0)
            key(s, "ret", pause=1.0)
            return
        if "failed" in t and "install" in t:
            print("INSTALL_FAIL", flush=True)
            raise SystemExit(6)
        if i % 6 == 0:
            print(f"progress i={i}", flush=True)
    raise SystemExit("timeout")


if __name__ == "__main__":
    main()
