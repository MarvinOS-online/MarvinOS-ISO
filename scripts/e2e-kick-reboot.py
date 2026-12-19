#!/usr/bin/env python3
"""Kick Restart Now on Calamares finished page, or system_reset if stuck."""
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


def key(s, *codes, pause=0.15):
    qmp(s, "send-key", {"keys": [{"type": "qcode", "data": x} for x in codes]})
    time.sleep(pause)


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
    path = f"/tmp/e2e_reboot_{tag}"
    qmp(s, "screendump", {"filename": f"{path}.ppm"})
    time.sleep(0.3)
    subprocess.run(["convert", f"{path}.ppm", f"{path}.png"], check=False)
    r = subprocess.run(
        ["tesseract", f"{path}.png", "stdout", "-l", "eng", "--psm", "6"],
        capture_output=True,
        text=True,
    )
    t = " ".join((r.stdout or "").lower().split())
    print(f"{tag}: {t[:320]}", flush=True)
    return t


def still_finished(t: str) -> bool:
    if "unlock disk" in t or "please unlock" in t or "gnu grub" in t:
        return False
    return (
        ("install" in t and ("complete" in t or "installed" in t or "inst&llation" in t))
        or ("ferdig" in t)
        or ("marvinos is installed" in t)
    )


def main() -> None:
    s = connect()
    key(s, "esc", pause=0.4)
    t = shot(s, "before")
    if still_finished(t) or "finish" in t:
        abs_click(s, 640, 95)
        key(s, "alt", "r", pause=1.2)
        t = shot(s, "alt_r")
    if still_finished(t):
        key(s, "alt", "o", pause=1.2)  # Omstart
        t = shot(s, "alt_o")
    if still_finished(t):
        abs_click(s, 640, 95)
        for _ in range(14):
            key(s, "tab", pause=0.12)
        key(s, "spc", pause=0.8)
        key(s, "ret", pause=1.0)
        t = shot(s, "tab")
    if still_finished(t):
        print("FORCE_RESET", flush=True)
        qmp(s, "system_reset")
        time.sleep(4)
    shot(s, "after")
    print("DONE", flush=True)


if __name__ == "__main__":
    main()
