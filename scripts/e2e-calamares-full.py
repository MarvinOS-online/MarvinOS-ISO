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

_E2E_VMID = (os.environ.get("E2E_VMID") or "100").strip()
QMP = os.environ.get("E2E_QMP") or f"/var/run/qemu-server/{_E2E_VMID}.qmp"
# Must pass libpwquality (dictionary + score). Abc12345 fails "too simplistic".
PW = "M4rvinOS9Test42"
USER = "Marvin"
TAG = "e2e_full"
SHOT_DIR = Path(os.environ.get("E2E_SHOT_DIR", "")) if os.environ.get("E2E_SHOT_DIR") else None
NO_LUKS = (os.environ.get("E2E_NO_LUKS") or "").strip().lower() in ("1", "true", "yes")

# Calamares branding uses windowExpanding: fullscreen on 1280×800 (no WM title
# bar — content goes edge-to-edge under the GNOME panel). Focus clicks must hit
# inert sidebar chrome, not the old windowed title-bar Y≈95.
FOCUS_XY = (90, 72)  # product logo / top of left sidebar (never toggles settings)
# Users page (fullscreen 1280×800) — measured live on VM100:
# Full name ≈Y112–135; Login ≈176–199; Hostname ≈264–287.
# (520,155) sat *between* Full name and Login and desynced Tab.
USERS_FULLNAME_XY = (520, 125)
USERS_LOGIN_XY = (520, 187)
USERS_HOSTNAME_XY = (520, 275)
# Password + confirm side-by-side ≈Y368–391. Click + type (no ctrl-a on
# empty fields — miss + ctrl-a leaves Password blank / Confirm-only filled).
USERS_PW_XY = (400, 378)
USERS_PW_CONFIRM_XY = (800, 378)
# Reuse checkbox ≈(255,443) while root section visible. After Reuse is on,
# root fields collapse and Validate moves up to ≈(255,514).
USERS_REUSE_ROOT_XY = (255, 443)
USERS_VALIDATE_XY = (255, 514)  # click AFTER Reuse (layout shift)
# Partitions: passphrase/confirm fields sit just above the disk bars (~Y 580–600
# on 1280×800 fullscreen). Y≤560 is empty white; Y≥620 hits the Current map.
PART_ENCRYPT_YS = (585, 590, 595, 600)
PART_PASSPHRASE_X = 480  # left field center (~x333–630)
PART_CONFIRM_X = 760  # right field center (~x638–900)
# Extras rows on 1280×800. packagechooserq.qml MouseArea ignores clicks on the
# checkbox itself (`mouse.x < box.width + 20`); click the row label instead.
# Measured 2026-12-19 from VM102 1280×800 extras shot: Headless title y≈246,
# OpenSSH y≈298, wipe y≈380. y=222 hit Full Graphical. Do not click x≈265.
EXTRAS_HEADLESS_XY = (500, 246)
EXTRAS_SSH_XY = (500, 298)
# Wipe is a toggle — click ONCE. Never multi-click (re-enables → 2TiB hang).
EXTRAS_WIPE_XY = (500, 380)
# Footer on fullscreen 1280×800 (measured from shot): Back≈1045, Next≈1135,
# Cancel≈1230; label baseline ~Y785. (1080,775) was Back — do not use.
FOOTER_NEXT_XYS = ((1135, 785), (1145, 785), (1125, 788), (1155, 780))
CANCEL_DIALOG_XY = (560, 470)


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


# QMP qcodes for punctuation — bare "/" "-" etc. are NOT valid qcodes and
# silently fail, which broke wipe-skip planting (`touch /tmp/...` never typed).
_TYPE_SPECIAL = {
    " ": ("spc",),
    "-": ("minus",),
    "/": ("slash",),
    ".": ("dot",),
    ",": ("comma",),
    ";": ("semicolon",),
    "'": ("apostrophe",),
    '"': ("shift", "apostrophe"),
    "%": ("shift", "5"),
    "=": ("equal",),
    ">": ("shift", "dot"),
    "_": ("shift", "minus"),
    ":": ("shift", "semicolon"),
    "!": ("shift", "1"),
}


def type_text(s, text):
    for ch in text:
        if ch in _TYPE_SPECIAL:
            key(s, *_TYPE_SPECIAL[ch], pause=0.05)
        elif ch.isupper():
            key(s, "shift", ch.lower(), pause=0.05)
        elif ch.isalnum():
            key(s, ch, pause=0.05)
        else:
            print(f"TYPE_TEXT_SKIP_CHAR {ch!r}", flush=True)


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
    # Fullscreen Calamares has no decorated title bar — click sidebar logo.
    abs_click(s, FOCUS_XY[0], FOCUS_XY[1])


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
    # Firmware / Flatpak / Snap are always-on (no Extras ids). Sticky only
    # needs profile + optional SSH for late shellprocess wrappers.
    if profile == "headless":
        ids = "headless,ssh"
    else:
        ids = "ssh"
    print(f"EXTRAS_STICKY_TYPE ids={ids}", flush=True)
    # Open terminal (GNOME)
    key(s, "ctrl", "alt", "t", pause=1.5)
    time.sleep(1.0)
    # In case Activities stole focus
    key(s, "esc", pause=0.3)
    # Write sticky on the live host AND into every visible calamares-root so
    # late jobs that run with TARGET_ROOT=/ (target chroot) still see ids.
    # Prefer Alt+F2 run dialog (no sudo) — gnome-terminal + sudo was unreliable.
    # Wipe job hard-skips when /tmp/marvinos-skip-luks-wipe exists.
    key(s, "alt", "f2", pause=0.8)
    time.sleep(0.5)
    type_text(
        s,
        f"bash -c \"printf '%s' '{ids}' >/tmp/marvinos-extras-ids; "
        f"printf skip >/tmp/marvinos-luks-wipe.pref; "
        f"touch /tmp/marvinos-skip-luks-wipe; sync\"",
    )
    key(s, "ret", pause=1.2)
    key(s, "esc", pause=0.3)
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

def extras_ids_for_profile(profile: str | None = None) -> str:
    profile = (profile or os.environ.get("E2E_PROFILE") or "desktop").strip().lower()
    return "headless,ssh" if profile == "headless" else "ssh"


def plant_wipe_skip(s) -> None:
    """Create /tmp/marvinos-skip-luks-wipe via Alt+F2 (no sudo). Product wipe default stays ON.

    GNOME Run execs argv directly — do NOT use `bash -c touch /path` (that runs
    `touch` with no operands). Prefer bare `touch` / one quoted `bash -c '…'`.
    Do **not** rewrite extras ids to bare `ssh` — that wiped Headless on VM102.
    """
    print("PLANT_WIPE_SKIP", flush=True)
    key(s, "esc", pause=0.3)
    # Bare touch — Run dialog can exec it without a shell.
    key(s, "alt", "f2", pause=0.8)
    time.sleep(0.4)
    type_text(s, "touch /tmp/marvinos-skip-luks-wipe")
    key(s, "ret", pause=0.9)
    ids = extras_ids_for_profile()
    # Sticky ids + pref in one bash -c (quotes required so -c gets the whole script).
    key(s, "alt", "f2", pause=0.8)
    time.sleep(0.4)
    type_text(
        s,
        f"bash -c 'printf %s {ids}>/tmp/marvinos-extras-ids; printf skip>/tmp/marvinos-luks-wipe.pref; sync'",
    )
    key(s, "ret", pause=1.0)
    key(s, "esc", pause=0.3)
    focus_title(s)
    print(f"PLANT_WIPE_SKIP_DONE ids={ids}", flush=True)


def main():
    s = connect()
    key(s, "esc", pause=0.4)
    t, cur_png = shot(s, "start")
    # Before any Calamares progress — wipe job checks this file first.
    plant_wipe_skip(s)
    t, cur_png = shot(s, "start_after_skip")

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
            abs_click(s, CANCEL_DIALOG_XY[0], CANCEL_DIALOG_XY[1])
            t, cur_png = shot(s, f"cancel{round_i}")
            continue

        if "welcome to the calamares" in t and "license agreement" not in t:
            print("WELCOME", flush=True)
            save_phase(cur_png, "05_calamares_welcome.png")
            plant_wipe_skip(s)  # again in case first plant raced desktop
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
            # Never let random-wipe run (2TiB hang). Uncheck UI if still listed;
            # always re-plant skip files so the wipe job no-ops even if GS lags.
            # Product default: wipe follows Encrypt — non-LUKS Extras must not
            # plant luks-wipe (that would mean applyEncryptionWipeDefault failed).
            if NO_LUKS and ("luks-wipe" in t or "random-wipe" in t):
                print(
                    "WIPE_DEFAULT_BUG: non-LUKS Summary still lists wipe "
                    "(Encrypt-off should default wipe off)",
                    flush=True,
                )
                raise SystemExit("wipe default not linked to Encrypt (non-LUKS)")
            if (not NO_LUKS) and ("luks-wipe" in t or "random-wipe" in t):
                print("WIPE_DEFAULT_OK_LUKS: Summary lists wipe (Encrypt on)", flush=True)
            if "luks-wipe" in t or "random-wipe" in t:
                print("SUMMARY_WIPE_STILL_ON — backing to Extras", flush=True)
                focus_title(s)
                key(s, "alt", "b", pause=1.0)
                time.sleep(1.0)
                abs_click(s, EXTRAS_WIPE_XY[0], EXTRAS_WIPE_XY[1])
                time.sleep(0.5)
                plant_wipe_skip(s)
                plant_extras_sticky(s, (os.environ.get("E2E_PROFILE") or "desktop").strip().lower())
                focus_title(s)
                alt_n(s)
                time.sleep(1.2)
                t, cur_png = shot(s, "summary_rewipe")
                save_phase(cur_png, "12_calamares_summary.png", overwrite=True)
                if "luks-wipe" in t or "random-wipe" in t:
                    # UI still shows wipe — proceed anyway; skip file + sticky
                    # pref=skip make marvinos-luks-prep-wipe a no-op.
                    print(
                        "SUMMARY_WIPE_UI_STILL_ON — proceeding with skip plant "
                        "(wipe job will no-op)",
                        flush=True,
                    )
                    plant_wipe_skip(s)
            else:
                # Belt-and-suspenders even when Summary OCR looks clean.
                plant_wipe_skip(s)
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
            or ("full graphical desktop" in t)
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
                # Rows (top→bottom): Full Desktop, Headless, SSH, Random-wipe
                # (default ON), Passwordless. QML MouseArea toggles once — no
                # trailing Space. Random-wipe MUST be unchecked (2TiB hang).
                if profile == "headless":
                    abs_click(s, EXTRAS_HEADLESS_XY[0], EXTRAS_HEADLESS_XY[1])
                    time.sleep(0.5)
                    print("EXTRAS_HEADLESS_CHECKED", flush=True)
                else:
                    abs_click(s, EXTRAS_SSH_XY[0], EXTRAS_SSH_XY[1])
                    time.sleep(0.5)
                    print("EXTRAS_SSH_CHECKED", flush=True)
                # Wipe default now follows Encrypt: LUKS → on, plain → off.
                # E2E always skips the slow wipe: click once only when LUKS (default on).
                if not NO_LUKS:
                    abs_click(s, EXTRAS_WIPE_XY[0], EXTRAS_WIPE_XY[1])
                    time.sleep(0.45)
                    print("EXTRAS_WIPE_CLICKED (LUKS default on → uncheck for e2e)", flush=True)
                else:
                    print("EXTRAS_WIPE_LEFT_OFF (non-LUKS default)", flush=True)
                t_after, png_after = shot(s, f"ex_checked{round_i}")
                save_phase(png_after, "11b_calamares_extras_after.png", overwrite=True)
                if profile == "headless" and "headless" not in t_after:
                    print("EXTRAS_HEADLESS_OCR_MISS", flush=True)
                    raise SystemExit(8)
                plant_extras_sticky(s, profile)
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
                    print("EXTRAS_CLICK_NEXT", flush=True)
                    for nx, ny in FOOTER_NEXT_XYS:
                        abs_click(s, nx, ny)
                        time.sleep(0.35)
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
            print("PARTITIONS_NO_LUKS" if NO_LUKS else "PARTITIONS", flush=True)
            # Dismiss any NM dialog / Activities overlay first
            key(s, "esc", pause=0.3)
            key(s, "esc", pause=0.2)
            focus_title(s)
            if NO_LUKS:
                # Encrypt checkbox sits on the same row as passphrase (~Y585–600),
                # left of the label — NOT above (Y≤575 hits swap/btrfs dropdowns).
                # One click unchecks; Next enables with empty passphrase fields.
                left = False
                # OCR: "Encrypt" label ≈(219,586); checkbox is left of the label.
                for cy in (592, 588, 595, 585, 600):
                    for cx in (205, 198, 212, 190, 220):
                        abs_click(s, cx, cy)
                        time.sleep(0.3)
                        t_try, part_png = shot(s, f"part_noluks{round_i}_x{cx}_y{cy}")
                        save_phase(part_png, "09_calamares_partitions.png", overwrite=True)
                        focus_title(s)
                        time.sleep(0.25)
                        alt_n(s)
                        time.sleep(1.2)
                        t, cur_png = shot(s, f"partn_noluks{round_i}_x{cx}_y{cy}")
                        if "cancel installation" in t or "avbryte" in t:
                            key(s, "esc", pause=0.4)
                            abs_click(s, CANCEL_DIALOG_XY[0], CANCEL_DIALOG_XY[1])
                            focus_title(s)
                            t, cur_png = shot(s, f"partn_noluks{round_i}_cancel")
                        if any(
                            needle in t
                            for needle in (
                                "what is your name",
                                "full name",
                                "login name",
                                "create a user",
                            )
                        ):
                            print(f"PARTITIONS_NO_LUKS_LEFT x={cx} y={cy}", flush=True)
                            left = True
                            break
                        if any(
                            needle in t
                            for needle in ("keyboard model", "test your keyboard")
                        ) or ("english (" in t and "erase disk" not in t):
                            print(
                                f"PARTITIONS_NO_LUKS_BACK_MISHIT x={cx} y={cy}",
                                flush=True,
                            )
                            focus_title(s)
                            alt_n(s)
                            time.sleep(1.0)
                            continue
                    if left:
                        break
                if left:
                    continue
                print("PARTITIONS_NO_LUKS_STILL_HERE", flush=True)
                continue
            # Encrypt passphrase/confirm — measured ~Y590 on fullscreen 1280×800.
            for y in PART_ENCRYPT_YS:
                abs_click(s, 330, y)  # ensure Encrypt checkbox area has focus nearby
                time.sleep(0.2)
                abs_click(s, PART_PASSPHRASE_X, y)
                key(s, "ctrl", "a")
                key(s, "backspace")
                type_text(s, PW)
                abs_click(s, PART_CONFIRM_X, y)
                key(s, "ctrl", "a")
                key(s, "backspace")
                type_text(s, PW)
                time.sleep(0.5)
                t_try, part_png = shot(s, f"part{round_i}_y{y}")
                save_phase(part_png, "09_calamares_partitions.png", overwrite=True)
                # Leave pw fields via sidebar focus, then Alt+N; if still here, footer Next.
                focus_title(s)
                time.sleep(0.35)
                alt_n(s)
                time.sleep(1.2)
                t, cur_png = shot(s, f"partn{round_i}_y{y}")
                if "cancel installation" in t or "avbryte" in t:
                    key(s, "esc", pause=0.4)
                    abs_click(s, CANCEL_DIALOG_XY[0], CANCEL_DIALOG_XY[1])
                    focus_title(s)
                    t, cur_png = shot(s, f"partn{round_i}_cancel")
                # Success = Users (or later). Keyboard = Back mishit — keep trying.
                if any(
                    x in t
                    for x in ("what is your name", "full name", "login name", "create a user")
                ):
                    print(f"PARTITIONS_LEFT y={y}", flush=True)
                    break
                if any(
                    x in t
                    for x in ("keyboard model", "test your keyboard")
                ) or (
                    "english (" in t and "erase disk" not in t
                ):
                    print(f"PARTITIONS_BACK_MISHIT y={y}", flush=True)
                    focus_title(s)
                    alt_n(s)  # Keyboard → Partitions again
                    time.sleep(1.0)
                    t, cur_png = shot(s, f"partn{round_i}_reenter")
                    continue
                if any(
                    x in t
                    for x in ("erase disk", "encrypt system", "replace a partition")
                ):
                    print(f"PARTITIONS_RETRY y={y}", flush=True)
                    # Prefer measured footer Next (not Back≈1045)
                    focus_title(s)
                    for nx, ny in FOOTER_NEXT_XYS:
                        abs_click(s, nx, ny)
                        time.sleep(0.4)
                        t, cur_png = shot(s, f"partn{round_i}_next{ny}")
                        if any(
                            x in t
                            for x in (
                                "what is your name",
                                "full name",
                                "login name",
                                "create a user",
                            )
                        ):
                            print(f"PARTITIONS_LEFT next=({nx},{ny})", flush=True)
                            break
                        if any(
                            x in t
                            for x in ("keyboard model", "test your keyboard")
                        ):
                            print(f"PARTITIONS_BACK_MISHIT next=({nx},{ny})", flush=True)
                            focus_title(s)
                            alt_n(s)
                            time.sleep(1.0)
                            t, cur_png = shot(s, f"partn{round_i}_reenter2")
                    else:
                        continue
                    break
                # Left partitions to some other page (Users already handled)
                print(f"PARTITIONS_LEFT y={y} page_unknown", flush=True)
                break
            else:
                print("PARTITIONS_CLICK_NEXT", flush=True)
                focus_title(s)
                for nx, ny in FOOTER_NEXT_XYS:
                    abs_click(s, nx, ny)
                    time.sleep(0.35)
                time.sleep(1.0)
                t, cur_png = shot(s, f"partn{round_i}_click")
            continue

        if any(x in t for x in ("what is your name", "full name", "login name", "create a user", "pick your user")):
            print("USERS", flush=True)
            global _USERS_CHECKBOXES_DONE
            # Fullscreen: one Full-name click, then Tab chain (hostname/pw abs
            # clicks miss and dump the password into Login as bc12345).
            abs_click(s, USERS_FULLNAME_XY[0], USERS_FULLNAME_XY[1])
            time.sleep(0.2)
            key(s, "ctrl", "a", pause=0.1)
            key(s, "backspace", pause=0.1)
            type_text(s, USER)
            time.sleep(0.2)
            for val in ("marvin", "marvinos"):
                key(s, "tab", pause=0.2)
                key(s, "ctrl", "a", pause=0.1)
                key(s, "backspace", pause=0.1)
                type_text(s, val)
                time.sleep(0.2)
            key(s, "tab", pause=0.2)  # Show passwords
            key(s, "tab", pause=0.2)  # Password
            type_text(s, PW)
            time.sleep(0.2)
            key(s, "tab", pause=0.2)  # Confirm
            type_text(s, PW)
            time.sleep(0.3)
            if not _USERS_CHECKBOXES_DONE:
                # usersq: no Reuse-root checkbox anymore (blank root = disable).
                # Strong PW above should pass quality; leave Validate checked.
                # Ensure autologin on (checkbox ≈Y600–640 on 1280×800 fullscreen).
                for y in (600, 615, 625, 635, 645):
                    abs_click(s, 255, y)
                    time.sleep(0.15)
                _USERS_CHECKBOXES_DONE = True
            _, users_png = shot(s, f"users_filled{round_i}")
            save_phase(users_png, "10_calamares_users.png", overwrite=True)
            focus_title(s)
            time.sleep(0.3)
            alt_n(s)
            time.sleep(1.5)
            t, cur_png = shot(s, f"users{round_i}")
            if any(
                x in t
                for x in ("what is your name", "full name", "login name", "pick your user")
            ):
                print("USERS_FOOTER_NEXT", flush=True)
                focus_title(s)
                for nx, ny in FOOTER_NEXT_XYS:
                    abs_click(s, nx, ny)
                    time.sleep(0.4)
                    t, cur_png = shot(s, f"users_next{ny}")
                    if not any(
                        x in t
                        for x in (
                            "what is your name",
                            "full name",
                            "login name",
                            "pick your user",
                        )
                    ):
                        print(f"USERS_LEFT next=({nx},{ny})", flush=True)
                        break
            continue

        print(f"UNKNOWN round={round_i}", flush=True)
        focus_title(s)
        alt_n(s)
        time.sleep(1.0)
        t, cur_png = shot(s, f"unk{round_i}")
    else:
        raise SystemExit("could not start install")

    # Keep clean slideshow visible for 13a/13b screenshots, then open Toggle Log
    # (fullscreen: "Toggle log" text ≈1120,712 — old 1225,760 missed near Cancel).
    for i in range(900):
        time.sleep(10)
        t, png = shot(s, f"p{i}")
        if i == 2:
            save_phase(png, "13b_calamares_installing_slideshow.png")
            abs_click(s, 1120, 712)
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
