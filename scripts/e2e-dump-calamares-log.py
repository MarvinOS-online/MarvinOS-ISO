#!/usr/bin/env python3
"""Copy Calamares session.log from live guest onto ESP for host mount."""
from __future__ import annotations

import json
import socket
import subprocess
import time

QMP = "/var/run/qemu-server/100.qmp"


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


def type_text(s, text, pause=0.035):
    special = {
        " ": ("spc",),
        "-": ("minus",),
        "_": ("shift", "minus"),
        "/": ("slash",),
        ".": ("dot",),
        "*": ("shift", "8"),
        "~": ("shift", "grave_accent"),
        "'": ("apostrophe",),
        '"': ("shift", "apostrophe"),
        "=": ("equal",),
        ";": ("semicolon",),
        ":": ("shift", "semicolon"),
        ">": ("shift", "dot"),
        "$": ("shift", "4"),
        "(": ("shift", "9"),
        ")": ("shift", "0"),
        "[": ("bracket_left",),
        "]": ("bracket_right",),
        "|": ("shift", "backslash"),
        "\\": ("backslash",),
        "&": ("shift", "7"),
        "\n": ("ret",),
    }
    for ch in text:
        if ch in special:
            key(s, *special[ch], pause=pause)
        elif ch.isupper():
            key(s, "shift", ch.lower(), pause=pause)
        else:
            key(s, ch, pause=pause)


def shot(s, tag):
    path = f"/tmp/e2e_dump_{tag}"
    qmp(s, "screendump", {"filename": f"{path}.ppm"})
    time.sleep(0.3)
    subprocess.run(["convert", f"{path}.ppm", f"{path}.png"], check=False)
    r = subprocess.run(
        ["tesseract", f"{path}.png", "stdout", "-l", "eng", "--psm", "6"],
        capture_output=True,
        text=True,
    )
    t = " ".join((r.stdout or "").lower().split())
    print(f"{tag}: {t[:250]}", flush=True)
    return t


def main() -> None:
    s = connect()
    key(s, "esc", pause=0.4)
    key(s, "esc", pause=0.4)
    print("OPEN_TERMINAL", flush=True)
    key(s, "ctrl", "alt", "t", pause=2.5)
    shot(s, "term0")
    # Short robust dump onto ESP
    cmd = (
        "sudo bash -c '"
        "mount /dev/sda1 /mnt; "
        "f=$(ls /root/.cache/Calamares/Calamares/session.log "
        "/root/.cache/calamares/session.log "
        "/home/*/.cache/Calamares/Calamares/session.log 2>/dev/null | head -1); "
        "echo LOG=$f | tee /mnt/marvinos-calamares-meta.txt; "
        "cp -a \"$f\" /mnt/marvinos-calamares-session.log; "
        "tail -n 300 \"$f\" > /mnt/marvinos-calamares-tail.txt; "
        "ls -la /root/.cache/Calamares /home/*/.cache/Calamares 2>/dev/null "
        "| tee /mnt/marvinos-cache-ls.txt; "
        "sync; umount /mnt; echo DUMP_DONE"
        "'"
    )
    type_text(s, cmd, pause=0.03)
    key(s, "ret", pause=10.0)
    shot(s, "term1")
    print("DUMP_TYPED", flush=True)


if __name__ == "__main__":
    main()
