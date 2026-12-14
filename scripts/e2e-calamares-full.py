#!/usr/bin/env python3
"""Drive Calamares from whatever page we're on through Restart Now."""
from __future__ import annotations

import json
import socket
import subprocess
import time

from PIL import Image

QMP = "/var/run/qemu-server/100.qmp"
PW = "Abc12345"
USER = "Marvin"
TAG = "e2e_full"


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
    return t, f"{path}.png"


def red_count(png):
    im = Image.open(png).convert("RGB")
    w, h = im.size
    n = 0
    for y in range(int(h * 0.55), int(h * 0.95)):
        for x in range(int(w * 0.15), int(w * 0.85)):
            r, g, b = im.getpixel((x, y))
            if r > 160 and g < 90 and b < 90 and r - g > 80:
                n += 1
    return n


def focus_title(s):
    abs_click(s, 640, 95)


def alt_n(s):
    key(s, "alt", "n", pause=1.0)


def accept_license(s):
    # Four required accepts: AGPL, AS-IS, NVIDIA Driver, CUDA/cuDNN.
    print("ACCEPT_LICENSE", flush=True)
    key(s, "esc", pause=0.4)
    focus_title(s)
    for i in range(4):
        key(s, "tab", pause=0.15)
        key(s, "spc", pause=0.25)
        shot(s, f"lic_tab{i}")
    focus_title(s)
    alt_n(s)
    time.sleep(1.0)
    t, png = shot(s, "lic_after")
    # Still on license (Next blocked) — Tab/Space a few more, then Next
    if "license agreement" in t or "i accept" in t or "agpl" in t:
        focus_title(s)
        for i in range(6):
            key(s, "tab", pause=0.12)
            key(s, "spc", pause=0.2)
        focus_title(s)
        alt_n(s)
        time.sleep(1.0)
        t, _ = shot(s, "lic_neste")
        if "license agreement" in t or "i accept" in t:
            focus_title(s)
            for _ in range(14):
                key(s, "tab", pause=0.1)
            key(s, "spc", pause=0.5)
            t, _ = shot(s, "lic_neste2")
    return t

def main():
    s = connect()
    key(s, "esc", pause=0.4)
    t, _ = shot(s, "start")

    for round_i in range(40):
        if "type to search" in t or "type tosearch" in t:
            key(s, "esc", pause=0.4)
            t, _ = shot(s, f"esc{round_i}")

        # Offline e2e: GNOME "connection failed" / NM dialogs steal focus
        if any(
            x in t
            for x in (
                "connection failed",
                "activation of network",
                "network connection failed",
                "wired connection",
            )
        ):
            print("DISMISS_NET_DIALOG", flush=True)
            key(s, "esc", pause=0.4)
            key(s, "ret", pause=0.3)
            key(s, "esc", pause=0.3)
            focus_title(s)
            t, _ = shot(s, f"netdlg{round_i}")
            continue

        if "cancel installation" in t or "avbryte" in t:
            key(s, "esc", pause=0.5)
            abs_click(s, 560, 470)
            t, _ = shot(s, f"cancel{round_i}")
            continue

        if "welcome to the calamares" in t and "license agreement" not in t:
            print("WELCOME", flush=True)
            focus_title(s)
            alt_n(s)
            time.sleep(1.2)
            t, _ = shot(s, f"wel{round_i}")
            continue

        if (
            "license agreement" in t
            or "i accept" in t
            or ("nvidia" in t and "license" in t)
            or "agpl" in t
            or ("cuda" in t and "eula" in t)
        ):
            t = accept_license(s)
            continue

        # Summary BEFORE Location — summary text mentions timezone/america/plassering
        if any(x in t for x in ("this is an overview", "ready to install")) or (
            "oppsummering" in t and "set timezone" in t
        ):
            print("SUMMARY", flush=True)
            focus_title(s)
            key(s, "alt", "i", pause=1.0)
            time.sleep(1.0)
            key(s, "spc", pause=1.0)
            key(s, "ret", pause=1.0)
            time.sleep(3.0)
            t, _ = shot(s, "inst")
            if any(
                x in t
                for x in (
                    "erase disk",
                    "encrypt system",
                    "what is your name",
                    "license agreement",
                    "welcome to the calamares",
                    "optional extras",
                    "this is an overview",
                )
            ):
                print("INSTALL_NOT_STARTED", flush=True)
                raise SystemExit(5)
            print("INSTALL_STARTED", flush=True)
            break

        # Location: Esc then Alt+N (no title click)
        if any(x in t for x in ("region:", "zone:", "system locale", "select your location")) and (
            "overview" not in t and "install procedure" not in t
        ):
            print("LOCATION", flush=True)
            key(s, "esc", pause=0.5)
            alt_n(s)
            time.sleep(1.2)
            t, _ = shot(s, f"loc{round_i}")
            continue

        # Keyboard: title → Alt+N only (no filter typing)
        if ("keyboard model" in t or "test your keyboard" in t or ("english (" in t and "tastatur" in t)) and (
            "license" not in t
        ):
            print("KEYBOARD", flush=True)
            focus_title(s)
            alt_n(s)
            time.sleep(1.2)
            t, _ = shot(s, f"kbd{round_i}")
            continue

        if any(x in t for x in ("erase disk", "encrypt system", "passphrase", "replace a partition")):
            print("PARTITIONS", flush=True)
            # Dismiss any NM dialog overlay first
            key(s, "esc", pause=0.3)
            focus_title(s)
            # Encrypt/passphrase row for windowSize 1100×700 (Y≈602).
            abs_click(s, 330, 602)
            time.sleep(0.35)
            abs_click(s, 330, 602)
            time.sleep(0.35)
            abs_click(s, 520, 602)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, PW)
            abs_click(s, 780, 602)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, PW)
            time.sleep(0.8)
            t, _ = shot(s, f"part{round_i}")
            focus_title(s)
            alt_n(s)
            time.sleep(1.5)
            t, _ = shot(s, f"partn{round_i}")
            continue

        if any(x in t for x in ("what is your name", "full name", "login name", "create a user", "pick your user")):
            print("USERS", flush=True)
            # Always clear before type — retries otherwise append "MarvinMarvin…"
            abs_click(s, 520, 187)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, USER)
            abs_click(s, 520, 247)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, "marvin")
            abs_click(s, 520, 330)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, "marvinos")
            abs_click(s, 318, 488)  # reuse root
            time.sleep(0.3)
            abs_click(s, 500, 428)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, PW)
            key(s, "tab", pause=0.3)
            key(s, "ctrl", "a")
            key(s, "backspace")
            type_text(s, PW)
            abs_click(s, 305, 563)  # uncheck validate (checkmark click)
            abs_click(s, 520, 187)
            focus_title(s)
            alt_n(s)
            time.sleep(1.5)
            t, _ = shot(s, f"users{round_i}")
            continue

        if any(x in t for x in ("optional extras", "flathub", "random-wipe", "random wipe")):
            print("EXTRAS", flush=True)
            focus_title(s)
            alt_n(s)
            time.sleep(1.5)
            t, _ = shot(s, f"ex{round_i}")
            continue

        print(f"UNKNOWN round={round_i}", flush=True)
        focus_title(s)
        alt_n(s)
        time.sleep(1.0)
        t, _ = shot(s, f"unk{round_i}")
    else:
        raise SystemExit("could not start install")

    # Expand the in-window log so a later failure page OCR can include the error.
    focus_title(s)
    # "Toggle Log" is near the bottom-left of the progress page.
    abs_click(s, 120, 660)
    time.sleep(0.5)

    for i in range(900):
        time.sleep(10)
        t, png = shot(s, f"p{i}")
        # Failure page OCR often still contains "installation complete" / "marvinos
        # is installed" as leftover slideshow text — require no failure cues.
        # Require the word "failed" — OCR often mangles the Finish sidebar into
        # "installation fa" on the *success* page and caused false INSTALL_FAIL.
        failed = (
            "installation failed" in t
            or "install failed" in t
            or ("failed" in t and "install" in t
                and "connection failed" not in t
                and "network connection" not in t
                and "activation of network" not in t)
        )
        done = any(
            x in t
            for x in (
                "all done",
                "installation complete",
                "inst&llation complete",  # OCR often mangles 'a'
                "marvinos is installed",
                "restart now",
                "ferdig",
                "omstart",
            )
        ) or ("finished" in t and "partition" not in t and "erase" not in t)
        if done and failed:
            print("INSTALL_FAIL_PAGE", flush=True)
            # Keep guest up for host-side log dump; leave fail screenshot.
            subprocess.run(
                ["cp", "-a", png, "/tmp/e2e_install_fail.png"], check=False
            )
            raise SystemExit(6)
        if done and not failed:
            print("INSTALL_DONE", flush=True)
            focus_title(s)
            key(s, "alt", "r", pause=1.0)
            key(s, "ret", pause=1.0)
            # Keep ISO on ide2 through first-boot auto-setup plant fallback;
            # detach only after login / setup-completed.
            return
        # Do not treat GNOME "connection failed" / NM dialogs as Calamares failure
        # (offline e2e often shows both "Installing…" and "connection failed").
        if failed:
            print("INSTALL_FAIL", flush=True)
            subprocess.run(
                ["cp", "-a", png, "/tmp/e2e_install_fail.png"], check=False
            )
            raise SystemExit(6)
        if "connection failed" in t or "activation of network" in t:
            key(s, "esc", pause=0.4)
        if i % 6 == 0:
            print(f"progress i={i}", flush=True)
    raise SystemExit("install timeout")


if __name__ == "__main__":
    main()
