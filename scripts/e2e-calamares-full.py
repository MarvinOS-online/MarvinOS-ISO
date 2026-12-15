#!/usr/bin/env python3
"""Drive Calamares from whatever page we're on through Restart Now."""
from __future__ import annotations

import json
import os
import shutil
import socket
import subprocess
import time
from pathlib import Path

from PIL import Image

QMP = "/var/run/qemu-server/100.qmp"
PW = "Abc12345"
USER = "Marvin"
TAG = "e2e_full"
SHOT_DIR = Path(os.environ.get("E2E_SHOT_DIR", "")) if os.environ.get("E2E_SHOT_DIR") else None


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
    time.sleep(0.15)
    qmp(s, "input-send-event", {"events": [{"type": "btn", "data": {"button": "left", "down": True}}]})
    time.sleep(0.10)
    qmp(s, "input-send-event", {"events": [{"type": "btn", "data": {"button": "left", "down": False}}]})
    time.sleep(0.35)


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


# Extras & Users checkboxes are toggles — only toggle once per run.
_EXTRAS_DONE = False
_USERS_CHECKBOXES_DONE = False


def plant_extras_sticky(s, profile: str) -> None:
    """Write Extras ids into the live guest so late shellprocess wrappers see them.

    Calamares GlobalStorage for packagechooserq has been unreliable (empty sync
    wiped the key; shellprocess then skipped). Sticky file is the reliable path.
    Live ISO has no qemu-guest-agent — plant via a terminal + typed commands.
    """
    if profile == "headless":
        ids = "headless,ssh,nonfree-firmware"
    else:
        ids = "ssh,nonfree-firmware,flathub,snap"
    print(f"EXTRAS_STICKY_TYPE ids={ids}", flush=True)
    # Open terminal (GNOME)
    key(s, "ctrl", "alt", "t", pause=1.5)
    time.sleep(1.0)
    # In case Activities stole focus
    key(s, "esc", pause=0.3)
    # Write sticky on the live host AND into every visible calamares-root so
    # late jobs that run with TARGET_ROOT=/ (target chroot) still see ids.
    type_text(
        s,
        f"sudo mkdir -p /var/lib/marvinos /tmp; "
        f"printf '%s' '{ids}' | sudo tee /tmp/marvinos-extras-ids /var/lib/marvinos/packagechooser-ids >/dev/null; "
        f"for d in /tmp/calamares-root-* /var/tmp/calamares-root-*; do "
        f"[ -d \"$d/etc\" ] || continue; "
        f"sudo mkdir -p \"$d/var/lib/marvinos\"; "
        f"printf '%s' '{ids}' | sudo tee \"$d/var/lib/marvinos/packagechooser-ids\" \"$d/tmp/marvinos-extras-ids\" >/dev/null; "
        f"done; sync; exit",
    )
    key(s, "ret", pause=1.0)
    # sudo may ask for live user password (marvin / blank on some live images)
    time.sleep(0.8)
    type_text(s, PW)
    key(s, "ret", pause=1.5)
    key(s, "ret", pause=0.5)
    # Refocus Calamares
    key(s, "alt", "tab", pause=0.8)
    focus_title(s)
    print("EXTRAS_STICKY_TYPED", flush=True)


def accept_license(s, cur_png=""):
    # Stock Calamares license page: one global accept checkbox covering AGPLv3,
    # AS-IS, NVIDIA Driver, and CUDA/cuDNN EULAs.
    print("ACCEPT_LICENSE", flush=True)
    if cur_png:
        save_phase(cur_png, "06a_calamares_license_before.png")
    key(s, "esc", pause=0.4)
    focus_title(s)
    for i in range(4):
        key(s, "tab", pause=0.15)
        key(s, "spc", pause=0.25)
        _, p = shot(s, f"lic_tab{i}")
        save_phase(p, "06b_calamares_license_accepted.png", overwrite=True)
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
        _, p2 = shot(s, "lic_after_retry")
        save_phase(p2, "06b_calamares_license_accepted.png", overwrite=True)
        focus_title(s)
        alt_n(s)
        time.sleep(1.0)
        t, png = shot(s, "lic_neste")
        if "license agreement" in t or "i accept" in t:
            focus_title(s)
            for _ in range(14):
                key(s, "tab", pause=0.1)
            key(s, "spc", pause=0.5)
            t, png = shot(s, "lic_neste2")
    return t, png

def main():
    s = connect()
    key(s, "esc", pause=0.4)
    t, cur_png = shot(s, "start")

    for round_i in range(40):
        if "type to search" in t or "type tosearch" in t:
            key(s, "esc", pause=0.4)
            t, cur_png = shot(s, f"esc{round_i}")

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
            t, cur_png = shot(s, f"netdlg{round_i}")
            continue

        if "cancel installation" in t or "avbryte" in t:
            key(s, "esc", pause=0.5)
            abs_click(s, 560, 470)
            t, cur_png = shot(s, f"cancel{round_i}")
            continue

        if "welcome to the calamares" in t and "license agreement" not in t:
            print("WELCOME", flush=True)
            save_phase(cur_png, "05_calamares_welcome.png")
            focus_title(s)
            alt_n(s)
            time.sleep(1.2)
            t, cur_png = shot(s, f"wel{round_i}")
            continue

        # Summary FIRST — its package list mentions headless/flathub/openssh and
        # must not be mistaken for the Extras page.
        if any(x in t for x in ("this is an overview", "ready to install")) or (
            "oppsummering" in t and "set timezone" in t
        ):
            print("SUMMARY", flush=True)
            save_phase(cur_png, "12_calamares_summary.png")
            focus_title(s)
            key(s, "alt", "i", pause=1.0)
            time.sleep(1.0)
            key(s, "spc", pause=1.0)
            key(s, "ret", pause=1.0)
            time.sleep(3.0)
            t, cur_png = shot(s, "inst")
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
            save_phase(cur_png, "13a_calamares_installing.png")
            print("INSTALL_STARTED", flush=True)
            break

        # Extras BEFORE license — body mentions NVIDIA; sidebar lists "license".
        # Require Extras page chrome (not Summary package ids alone).
        if (
            "optional extras" in t
            or "install profile and extras" in t
            or ("choose install profile" in t)
            or (
                "headless (no graphical" in t
                and "this is an overview" not in t
                and "ready to install" not in t
            )
        ):
            print("EXTRAS", flush=True)
            global _EXTRAS_DONE
            profile = (os.environ.get("E2E_PROFILE") or "desktop").strip().lower()

            def dismiss_overlays():
                for _ in range(4):
                    key(s, "esc", pause=0.25)
                focus_title(s)

            dismiss_overlays()
            t0, png0 = shot(s, f"ex_pre{round_i}")
            save_phase(png0, "11a_calamares_extras_before.png")
            if "about calamares" in t0:
                print("EXTRAS_DISMISS_ABOUT", flush=True)
                dismiss_overlays()

            if not _EXTRAS_DONE:
                # Click row label inside the Calamares Extras card (1280x800).
                # QML MouseArea toggles CheckBox once on click — do NOT send
                # Space afterwards or it will uncheck the box!
                # Real UI click → QML syncChoice() → Calamares GlobalStorage →
                # shellprocess@marvinos-plant-extras-ids-from-gs (no sticky hack).
                if profile == "headless":
                    abs_click(s, 500, 210)  # Row 1: Headless (auto-enables SSH)
                    time.sleep(0.5)
                    print("EXTRAS_HEADLESS_CHECKED", flush=True)
                else:
                    abs_click(s, 500, 265)  # Row 2: OpenSSH server (+ fail2ban)
                    time.sleep(0.5)
                    print("EXTRAS_SSH_CHECKED", flush=True)
                _, png_after = shot(s, f"ex_checked{round_i}")
                save_phase(png_after, "11b_calamares_extras_after.png", overwrite=True)
                _EXTRAS_DONE = True
            else:
                print("EXTRAS_ALREADY_SET", flush=True)

            dismiss_overlays()
            focus_title(s)
            alt_n(s)
            time.sleep(1.2)
            t, cur_png = shot(s, f"ex{round_i}")
            if "about calamares" in t:
                print("EXTRAS_ABOUT_STILL", flush=True)
                dismiss_overlays()
                focus_title(s)
                alt_n(s)
                time.sleep(1.0)
                t, cur_png = shot(s, f"ex_about{round_i}")
            # Still on Extras — footer Next via many Tabs (avoid Help)
            if (
                "optional extras" in t
                or "install profile and extras" in t
                or "choose install profile" in t
            ) and "this is an overview" not in t:
                print("EXTRAS_FORCE_NEXT", flush=True)
                dismiss_overlays()
                focus_title(s)
                # Jump toward footer: End then Shift+Tab once often hits Next
                key(s, "end", pause=0.2)
                for _ in range(3):
                    key(s, "shift", "tab", pause=0.12)
                key(s, "spc", pause=0.4)
                key(s, "ret", pause=0.4)
                time.sleep(1.0)
                t, cur_png = shot(s, f"ex_force{round_i}")
                if "optional extras" in t and "overview" not in t:
                    # Last resort: click Next region (footer right)
                    abs_click(s, 1180, 760)
                    time.sleep(0.3)
                    abs_click(s, 1100, 720)
                    time.sleep(1.0)
                    t, cur_png = shot(s, f"ex_clicknext{round_i}")
            continue

        if (
            "license agreement" in t
            or "i accept" in t
            or "agpl" in t
            or ("cuda" in t and "eula" in t)
            or ("nvidia" in t and "license" in t and "optional extras" not in t
                and "install profile" not in t)
        ):
            t, cur_png = accept_license(s, cur_png)
            continue

        # Location: Esc then Alt+N (no title click)
        if any(x in t for x in ("region:", "zone:", "system locale", "select your location")) and (
            "overview" not in t and "install procedure" not in t
        ):
            print("LOCATION", flush=True)
            save_phase(cur_png, "07_calamares_location.png")
            key(s, "esc", pause=0.5)
            alt_n(s)
            time.sleep(1.2)
            t, cur_png = shot(s, f"loc{round_i}")
            continue

        # Keyboard: title → Alt+N only (no filter typing)
        if ("keyboard model" in t or "test your keyboard" in t or ("english (" in t and "tastatur" in t)) and (
            "license agreement" not in t and "i accept" not in t
        ):
            print("KEYBOARD", flush=True)
            save_phase(cur_png, "08_calamares_keyboard.png")
            focus_title(s)
            alt_n(s)
            time.sleep(1.2)
            t, cur_png = shot(s, f"kbd{round_i}")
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
            t, part_png = shot(s, f"part{round_i}")
            save_phase(part_png, "09_calamares_partitions.png", overwrite=True)
            focus_title(s)
            alt_n(s)
            time.sleep(1.5)
            t, cur_png = shot(s, f"partn{round_i}")
            continue

        if any(x in t for x in ("what is your name", "full name", "login name", "create a user", "pick your user")):
            print("USERS", flush=True)
            global _USERS_CHECKBOXES_DONE
            # Proven keyboard-first sequence: ONE focus click in Full name (520, 190),
            # then Tab through every control (immune to window Y jitter).
            abs_click(s, 520, 190)
            key(s, "ctrl", "a", pause=0.15)
            key(s, "backspace", pause=0.15)
            type_text(s, USER)
            time.sleep(0.25)
            key(s, "tab", pause=0.15)
            key(s, "ctrl", "a", pause=0.15)
            key(s, "backspace", pause=0.15)
            type_text(s, "marvin")
            time.sleep(0.25)
            key(s, "tab", pause=0.15)
            key(s, "ctrl", "a", pause=0.15)
            key(s, "backspace", pause=0.15)
            type_text(s, "marvinos")
            time.sleep(0.25)
            key(s, "tab", pause=0.15)  # Show passwords
            key(s, "tab", pause=0.15)  # Password
            key(s, "ctrl", "a", pause=0.15)
            key(s, "backspace", pause=0.15)
            type_text(s, PW)
            time.sleep(0.25)
            key(s, "tab", pause=0.15)  # Repeat password
            key(s, "ctrl", "a", pause=0.15)
            key(s, "backspace", pause=0.15)
            type_text(s, PW)
            time.sleep(0.25)
            if not _USERS_CHECKBOXES_DONE:
                key(s, "tab", pause=0.15)  # Reuse user password as root password
                key(s, "spc", pause=0.4)
                key(s, "tab", pause=0.15)  # Log in automatically
                key(s, "tab", pause=0.15)  # Validate password quality
                key(s, "spc", pause=0.4)
                _USERS_CHECKBOXES_DONE = True
            _, users_png = shot(s, f"users_filled{round_i}")
            save_phase(users_png, "10_calamares_users.png", overwrite=True)
            focus_title(s)
            alt_n(s)
            time.sleep(1.5)
            t, cur_png = shot(s, f"users{round_i}")
            continue

        print(f"UNKNOWN round={round_i}", flush=True)
        focus_title(s)
        alt_n(s)
        time.sleep(1.0)
        t, cur_png = shot(s, f"unk{round_i}")
    else:
        raise SystemExit("could not start install")

    # Keep clean slideshow visible for 13a/13b screenshots, then open Toggle Log
    # (bottom-right of progress bar at 1280x800: x≈1225, y≈730) for 13c.
    for i in range(900):
        time.sleep(10)
        t, png = shot(s, f"p{i}")
        if i == 2:
            save_phase(png, "13b_calamares_installing_slideshow.png")
            abs_click(s, 1225, 730)
            time.sleep(0.5)
        elif i == 12:
            save_phase(png, "13c_calamares_installing_log.png")
        # Failure page OCR often still contains "installation complete" / "marvinos
        # is installed" as leftover slideshow text — require no failure cues.
        # Require the word "failed" — OCR often mangles the Finish sidebar into
        # "installation fa" on the *success* page and caused false INSTALL_FAIL.
        # Failure dialog OCR explicitly says "Installation Failed" or
        # "External command finished with errors". Never match bare "failed" +
        # "install" — when Toggle Log is open, benign log lines like
        # "Setting hwclock failed" + sidebar "Install" false-trigger INSTALL_FAIL!
        failed = (
            "installation failed" in t
            or "install failed" in t
            or "external command finished with errors" in t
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
            save_phase(png, "14_calamares_FAIL.png", overwrite=True)
            print("INSTALL_FAIL_PAGE", flush=True)
            # Keep guest up for host-side log dump; leave fail screenshot.
            subprocess.run(
                ["cp", "-a", png, "/tmp/e2e_install_fail.png"], check=False
            )
            raise SystemExit(6)
        if done and not failed:
            save_phase(png, "14_calamares_finished.png", overwrite=True)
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
            save_phase(png, "14_calamares_FAIL.png", overwrite=True)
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
