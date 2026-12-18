#!/usr/bin/env python3
"""Continue Calamares from License (or later) after a stuck/partial run."""
from __future__ import annotations

import json
import socket
import subprocess
import time

QMP = "/var/run/qemu-server/100.qmp"
PW = "M4rvinOS9Test42"
USER = "Marvin"
TAG = "e2e_cont"


def connect() -> socket.socket:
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


def type_text(s, text: str):
    for ch in text:
        if ch == " ":
            key(s, "spc", pause=0.05)
        elif ch.isupper():
            key(s, "shift", ch.lower(), pause=0.05)
        else:
            key(s, ch, pause=0.05)


def abs_click(s, x: int, y: int, w=1280, h=800):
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
    qmp(s, "input-send-event", {"events": [{"type": "btn", "data": {"button": "left", "down": True}}]})
    time.sleep(0.05)
    qmp(s, "input-send-event", {"events": [{"type": "btn", "data": {"button": "left", "down": False}}]})
    time.sleep(0.25)


def shot(s, tag: str) -> str:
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
    print(f"{tag}: {t[:320]}", flush=True)
    return t


def focus_title(s):
    abs_click(s, 640, 95)


def alt_n(s):
    key(s, "alt", "n", pause=1.0)


def is_license(t: str) -> bool:
    return any(x in t for x in ("license agreement", "i accept the terms", "nvidia cuda", "eula", "agpl", "as-is", "cuda / cudnn", "redistributable"))


def is_location(t: str) -> bool:
    # Require body cues — sidebar always lists plassering
    return any(
        x in t
        for x in (
            "region",
            "timezone",
            "system locale",
            "zone:",
            "select your location",
            "where are you",
        )
    )


def is_keyboard(t: str) -> bool:
    return any(x in t for x in ("keyboard model", "keyboard layout", "test your keyboard", "english (us)")) and (
        "license" not in t
    )


def is_partitions(t: str) -> bool:
    return any(x in t for x in ("erase disk", "encrypt system", "passphrase", "alongside", "replace a partition"))


def is_users(t: str) -> bool:
    return any(x in t for x in ("full name", "your name", "login name", "create a user", "user name"))


def is_extras(t: str) -> bool:
    return any(x in t for x in ("optional extras", "flathub", "random wipe", "firmware"))


def is_summary(t: str) -> bool:
    return any(x in t for x in ("this is an overview", "ready to install", "oppsummering"))


def dismiss_cancel(s) -> str:
    t = shot(s, "pre")
    if "cancel installation" in t or "avbryte" in t or "virkelig" in t:
        print("DISMISS_CANCEL", flush=True)
        key(s, "esc", pause=0.5)
        # Nei button roughly left of dialog center
        abs_click(s, 560, 470)
        key(s, "esc", pause=0.4)
        t = shot(s, "post_cancel")
    return t


def accept_license(s) -> str:
    # Four required: AGPL, AS-IS, NVIDIA Driver, CUDA/cuDNN
    print("ACCEPT_LICENSE", flush=True)
    key(s, "esc", pause=0.3)
    focus_title(s)
    for _ in range(4):
        key(s, "tab", pause=0.15)
        key(s, "spc", pause=0.25)
    focus_title(s)
    alt_n(s)
    time.sleep(1.0)
    t = shot(s, "lic_after")
    if is_license(t):
        focus_title(s)
        for _ in range(6):
            key(s, "tab", pause=0.12)
            key(s, "spc", pause=0.2)
        focus_title(s)
        alt_n(s)
        time.sleep(0.8)
        t = shot(s, "lic_retry")
        if is_license(t):
            focus_title(s)
            for _ in range(12):
                key(s, "tab", pause=0.1)
            key(s, "spc", pause=0.5)
            t = shot(s, "lic_neste")
    return t



def do_location(s) -> str:
    print("LOCATION", flush=True)
    key(s, "esc", pause=0.5)
    alt_n(s)
    time.sleep(1.0)
    return shot(s, "loc")


def do_keyboard(s) -> str:
    print("KEYBOARD_ALT_N", flush=True)
    # No list typing — title-bar → Alt+N only
    focus_title(s)
    alt_n(s)
    time.sleep(1.2)
    return shot(s, "kbd")


def do_partitions(s) -> str:
    print("PARTITIONS_LUKS", flush=True)
    # Encrypt off→on clears polluted fields
    # windowSize 1100×700 → encrypt/passphrase row Y≈602
    abs_click(s, 330, 602)
    time.sleep(0.35)
    abs_click(s, 330, 602)
    time.sleep(0.35)
    abs_click(s, 520, 602)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    abs_click(s, 780, 602)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    time.sleep(0.8)
    t = shot(s, "part_filled")
    focus_title(s)
    alt_n(s)
    time.sleep(1.5)
    return shot(s, "part_next")


def do_users(s) -> str:
    print("USERS", flush=True)
    abs_click(s, 520, 187)
    type_text(s, USER)
    time.sleep(0.3)
    abs_click(s, 500, 428)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    key(s, "tab", pause=0.25)
    key(s, "ctrl", "a", pause=0.1)
    key(s, "backspace", pause=0.1)
    type_text(s, PW)
    # Uncheck validate
    abs_click(s, 305, 563)
    time.sleep(0.3)
    abs_click(s, 520, 187)
    focus_title(s)
    alt_n(s)
    time.sleep(1.5)
    return shot(s, "users_next")


def do_extras(s) -> str:
    print("EXTRAS", flush=True)
    # Order: Headless, OpenSSH, Accessories, Wipe, Firmware, Flathub, Snap, NOPASSWD.
    # Desktop e2e: check OpenSSH (default off); leave wipe unchecked (default off).
    t = shot(s, "extras_pre")
    focus_title(s)
    # Tab to OpenSSH row (2nd checkbox) → Space to enable SSH+fail2ban for guest verify
    for _ in range(2):
        key(s, "tab", pause=0.15)
    key(s, "spc", pause=0.25)
    # If wipe somehow checked, Tab to wipe (2 more) and Space to clear — defaults are off
    if "wipe" in t and "checked" in t:
        for _ in range(2):
            key(s, "tab", pause=0.15)
        key(s, "spc", pause=0.2)
    focus_title(s)
    alt_n(s)
    time.sleep(1.5)
    return shot(s, "extras_next")


def do_summary_install(s) -> str:
    print("SUMMARY_INSTALL", flush=True)
    focus_title(s)
    key(s, "alt", "i", pause=1.0)
    time.sleep(0.8)
    t = shot(s, "confirm")
    key(s, "spc", pause=1.0)
    key(s, "ret", pause=1.0)
    time.sleep(2.0)
    return shot(s, "inst_check")


def main() -> None:
    s = connect()
    t = dismiss_cancel(s)

    # Restore English UI if Norwegian Welcome language still recoverable — only if on Welcome
    if "velkommen" in t and "welcome to the calamares" in t and not is_license(t):
        print("TRY_RESTORE_ENGLISH", flush=True)
        abs_click(s, 370, 695)
        time.sleep(0.4)
        type_text(s, "American English")
        key(s, "ret", pause=0.8)
        focus_title(s)
        alt_n(s)
        t = shot(s, "welcome_en")

    for round_i in range(20):
        if "type to search" in t or "type tosearch" in t:
            key(s, "esc", pause=0.4)
            t = shot(s, f"esc{round_i}")

        if "cancel installation" in t or "avbryte" in t:
            t = dismiss_cancel(s)
            continue

        if is_license(t):
            t = accept_license(s)
            continue

        if is_location(t) or (
            "plassering" in t and "license" not in t and "tastatur" in t and "region" in t
        ):
            # Location page body often has map OCR junk; advance if not license/keyboard/partitions
            if not is_keyboard(t) and not is_partitions(t) and not is_users(t) and not is_license(t):
                # Heuristic: after license, next is location
                if "nvidia" not in t:
                    t = do_location(s)
                    continue

        if is_keyboard(t) or (
            "tastatur" in t
            and "layout" in t
            and not is_license(t)
            and not is_partitions(t)
        ):
            t = do_keyboard(s)
            continue

        if is_partitions(t):
            t = do_partitions(s)
            # maybe still partitions if mismatch
            if is_partitions(t):
                abs_click(s, 330, 602)
                time.sleep(0.3)
                abs_click(s, 330, 602)
                abs_click(s, 520, 602)
                key(s, "ctrl", "a")
                key(s, "backspace")
                type_text(s, PW)
                key(s, "tab", pause=0.2)
                key(s, "ctrl", "a")
                key(s, "backspace")
                type_text(s, PW)
                focus_title(s)
                alt_n(s)
                t = shot(s, "part_retry")
            continue

        if is_users(t):
            t = do_users(s)
            continue

        if is_extras(t):
            t = do_extras(s)
            continue

        if is_summary(t) or ("overview" in t) or ("install now" in t):
            t = do_summary_install(s)
            if any(x in t for x in ("erase disk", "passphrase", "full name", "license agreement", "welcome to the calamares")):
                print("INSTALL_NOT_STARTED", flush=True)
                raise SystemExit(5)
            print("INSTALL_STARTED", flush=True)
            break

        # Fallback: if still on license-ish sidebar after accept
        if "lisens" in t and "nvidia" in t:
            t = accept_license(s)
            continue

        # After license accept, Location often has weak OCR — try Esc+Alt+N once
        if "lisens" in t and "plassering" in t and "nvidia" not in t and "i accept" not in t:
            t = do_location(s)
            continue

        print(f"UNKNOWN_PAGE round={round_i}", flush=True)
        focus_title(s)
        alt_n(s)
        time.sleep(1.0)
        t = shot(s, f"unk{round_i}")
    else:
        raise SystemExit("could not reach install")

    # Wait for finished
    for i in range(900):
        time.sleep(10)
        t = shot(s, f"inst{i}")
        if any(x in t for x in ("all done", "installation complete", "restart now", "ferdig")) or (
            "finished" in t and "partition" not in t and "erase" not in t
        ):
            print("INSTALL_DONE", flush=True)
            focus_title(s)
            key(s, "alt", "r", pause=1.0)
            key(s, "ret", pause=1.0)
            return
        if "failed" in t and "install" in t:
            print("INSTALL_FAIL", flush=True)
            raise SystemExit(6)
        if i % 6 == 0:
            print(f"install progress i={i}", flush=True)
    raise SystemExit("install timeout")


if __name__ == "__main__":
    main()
