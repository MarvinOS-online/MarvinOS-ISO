#!/usr/bin/env python3
"""Always force Calamares Welcome language to American English before Next.

Never trust OCR of the combo label (it misreads Norsk as American English).
Exit 0 after setting; 42 if still clearly foreign afterward.
"""
from __future__ import annotations

import json
import os
import socket
import subprocess
import time

_E2E_VMID = (os.environ.get("E2E_VMID") or "100").strip()
QMP = os.environ.get("E2E_QMP") or f"/var/run/qemu-server/{_E2E_VMID}.qmp"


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


def type_text(s, text: str):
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
    path = f"/tmp/e2e_lang_{tag}"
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


def main() -> None:
    s = connect()
    key(s, "esc", pause=0.4)
    t = shot(s, "before")
    if "type to search" in t or "type tosearch" in t:
        key(s, "esc", pause=0.4)
        t = shot(s, "esc")

    if any(
        x in t
        for x in (
            "license agreement",
            "erase disk",
            "what is your name",
            "optional extras",
            "this is an overview",
            "keyboard model",
        )
    ):
        print("PAST_WELCOME", flush=True)
        raise SystemExit(0)

    print("FORCE_AMERICAN_ENGLISH", flush=True)
    abs_click(s, 640, 95)
    abs_click(s, 370, 695)
    time.sleep(0.5)
    # Clear any filter junk, type full label
    key(s, "ctrl", "a")
    key(s, "backspace")
    type_text(s, "American English")
    time.sleep(0.4)
    key(s, "ret", pause=1.0)
    key(s, "esc", pause=0.5)
    abs_click(s, 640, 95)
    t = shot(s, "after")
    # Prove English body still present; reject clear Norsk commit markers in combo area
    if "norsk" in t and "welcome to the calamares" not in t:
        print("LANG_STUCK", flush=True)
        raise SystemExit(42)
    if "welcome to the calamares" not in t and "license" not in t:
        # Still welcome-ish but OCR weak — allow runner to proceed; Calamares may be OK
        print("ENGLISH_SET_WEAK_OCR", flush=True)
        raise SystemExit(0)
    print("ENGLISH_SET", flush=True)
    raise SystemExit(0)


if __name__ == "__main__":
    main()
