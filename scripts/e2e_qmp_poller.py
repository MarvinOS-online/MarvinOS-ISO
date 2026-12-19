#!/usr/bin/env python3
"""Shared QMP OCR poller with a stuck watchdog.

Hard rule: if the OCR fingerprint (normalized screen text) does not change for
STUCK_SECS (default 180s / 3 minutes), treat the poller as stuck — reconnect
QMP and invoke the caller's recovery callback. Do not sit forever on identical
frames (Activities overlay, frozen init-premount fb, Welcome never advanced).
"""
from __future__ import annotations

import json
import re
import socket
import subprocess
import time
from collections.abc import Callable
from typing import Any

import os

_E2E_VMID = (os.environ.get("E2E_VMID") or "100").strip()
DEFAULT_QMP = os.environ.get("E2E_QMP") or f"/var/run/qemu-server/{_E2E_VMID}.qmp"
STUCK_SECS = 60  # 1 minute — user-requested poller watchdog


def connect(qmp_path: str = DEFAULT_QMP, tries: int = 60) -> socket.socket:
    for _ in range(tries):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(qmp_path)
            s.settimeout(25)
            s.recv(4096)
            s.sendall(b'{"execute":"qmp_capabilities"}\n')
            s.recv(4096)
            return s
        except Exception:
            time.sleep(1)
    raise RuntimeError(f"no qmp at {qmp_path}")


def qmp(s: socket.socket, cmd: str, args: dict[str, Any] | None = None) -> dict:
    msg: dict[str, Any] = {"execute": cmd}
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


def reconnect(old: socket.socket | None, qmp_path: str = DEFAULT_QMP) -> socket.socket:
    if old is not None:
        try:
            old.close()
        except Exception:
            pass
    time.sleep(0.5)
    return connect(qmp_path)


def fingerprint(text: str) -> str:
    """Normalize OCR for stuck detection — drop clock noise."""
    t = text.lower()
    t = re.sub(r"\bdec\s*\d{1,2}\b", "", t)
    t = re.sub(r"\b\d{1,2}:\d{2}\s*(am|pm)?\b", "", t)
    t = re.sub(r"\s+", " ", t).strip()
    return t[:240]


def shot_ocr(s: socket.socket, tag: str, prefix: str = "poll") -> str:
    path = f"/tmp/{prefix}_{tag}"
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


def poll(
    *,
    interval_secs: float = 10.0,
    stuck_secs: float = STUCK_SECS,
    max_iters: int = 800,
    qmp_path: str = DEFAULT_QMP,
    prefix: str = "poll",
    on_frame: Callable[[socket.socket, str, int], socket.socket | None],
    on_stuck: Callable[[socket.socket, str, int], socket.socket | None] | None = None,
    sock: socket.socket | None = None,
) -> socket.socket:
    """Poll OCR until on_frame raises SystemExit or returns with stop.

    on_frame(s, text, i) may return a (possibly new) socket, or None to keep s.
    Raise SystemExit from on_frame to end the poll successfully/failed.
    on_stuck is called when fingerprint unchanged for stuck_secs; should try
    recovery and return a socket (reconnect OK).
    """
    s = sock or connect(qmp_path)
    last_fp = ""
    last_change = time.monotonic()
    stuck_count = 0

    for i in range(max_iters):
        time.sleep(interval_secs)
        try:
            t = shot_ocr(s, f"p{i}", prefix=prefix)
        except Exception as e:
            print(f"POLL_OCR_ERR {e} — reconnect", flush=True)
            s = reconnect(s, qmp_path)
            continue

        fp = fingerprint(t)
        now = time.monotonic()
        if fp and fp != last_fp:
            last_fp = fp
            last_change = now
            stuck_count = 0
        elif now - last_change >= stuck_secs:
            stuck_count += 1
            print(
                f"POLL_STUCK {stuck_secs:.0f}s unchanged (n={stuck_count}) — "
                f"reconnect + recover. fp={fp[:80]!r}",
                flush=True,
            )
            s = reconnect(s, qmp_path)
            if on_stuck is not None:
                try:
                    news = on_stuck(s, t, i)
                    if news is not None:
                        s = news
                except SystemExit:
                    raise
                except Exception as e:
                    print(f"POLL_STUCK_RECOVER_ERR {e}", flush=True)
            last_change = time.monotonic()
            # Re-seed fingerprint after recovery attempt
            try:
                t = shot_ocr(s, f"stuck{i}", prefix=prefix)
                last_fp = fingerprint(t)
            except Exception:
                pass

        try:
            news = on_frame(s, t, i)
            if news is not None:
                s = news
        except SystemExit:
            raise

    raise SystemExit(f"poll timeout after {max_iters} iters")
