#!/usr/bin/env python3
"""Boot VM100 from DVD (OVMF Esc → Down×2 → Enter), then live GRUB Enter.
Leaves the guest at live desktop **or** Calamares Welcome (do not keep polling).

Uses e2e_qmp_poller: if OCR fingerprint unchanged for 3 minutes, reconnect QMP
and recover (Esc Activities / Enter GRUB / etc.)."""
from __future__ import annotations

import os
import shutil
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from e2e_qmp_poller import connect, poll, qmp, reconnect, shot_ocr  # noqa: E402

SHOT_DIR = Path(os.environ.get("E2E_SHOT_DIR", "")) if os.environ.get("E2E_SHOT_DIR") else None


def save_phase_shot(src_png: str, name: str) -> None:
    if not SHOT_DIR:
        return
    try:
        SHOT_DIR.mkdir(parents=True, exist_ok=True)
        dst = SHOT_DIR / name
        if not dst.exists() and Path(src_png).is_file():
            shutil.copy2(src_png, dst)
            print(f"SAVED_SHOT {dst}", flush=True)
    except Exception as e:
        print(f"SAVE_SHOT_ERR {name}: {e}", flush=True)


def key(s, *codes, pause=0.15):
    qmp(s, "send-key", {"keys": [{"type": "qcode", "data": x} for x in codes]})
    time.sleep(pause)


def is_ready(t: str) -> bool:
    if any(
        x in t
        for x in (
            "welcome to the calamares",
            "marvinos installer",
            "install marvinos",
            "calamares installer for marvinos",
        )
    ):
        return True
    if any(x in t for x in ("activities", "type to search", "type tosearch")) and (
        "welcome" in t or "installer" in t
    ):
        return True
    return False


def main() -> None:
    s = connect()
    print("SYSTEM_RESET", flush=True)
    qmp(s, "system_reset")
    time.sleep(3)
    s = reconnect(s)

    for i in range(40):
        time.sleep(1)
        t = shot_ocr(s, f"fb{i}", prefix="e2e_boot")
        if "guest has not initialized" in t or not t.strip():
            continue
        break
    else:
        raise SystemExit("no framebuffer")

    print("ESC_BOOT_MENU", flush=True)
    key(s, "esc", pause=1.2)
    t = ""
    for attempt in range(12):
        t = shot_ocr(s, f"menu0_{attempt}", prefix="e2e_boot")
        # Wait until OCR actually lists the boot rows. A bare
        # "please select boot device" header is not enough: VM101 missed the
        # installed MarvinOS EFI entry that way and Down×1 booted the disk.
        if "harddisk" in t and any(
            x in t for x in ("dud-rom", "dvd-rom", "cdrom", "cd/dvd", "qemu dvd")
        ):
            save_phase_shot(f"/tmp/e2e_boot_menu0_{attempt}.png", "01_ovmf_boot_menu.png")
            break
        time.sleep(0.8)
        if attempt in (3, 7):
            key(s, "esc", pause=1.0)
    # OVMF order varies. With installed EFI "MarvinOS" first:
    #   MarvinOS → Hard Disk → DVD-ROM → Firmware → Down×2 for DVD
    # Without: Hard Disk → DVD-ROM → Firmware → Down×1
    def looks_dvd(text: str) -> bool:
        return any(
            x in text
            for x in ("dud-rom", "dvd-rom", "cdrom", "cd/dvd", "qemu dvd", "cd/dvd rom")
        )

    def looks_firmware_setup(text: str) -> bool:
        return ("select language" in text and "device manager" in text) or (
            "boot maintenance" in text and "select language" in text
        )

    has_marvinos_efi = any(
        x in t for x in ("marvinos", "marv ind", "mary ind", "marvinds", "marv in")
    )
    downs = 2 if (has_marvinos_efi and looks_dvd(t) and "harddisk" in t) else 1
    print(f"BOOT_MENU_DOWNS={downs} marvinos_efi={has_marvinos_efi}", flush=True)
    for n in range(downs):
        key(s, "down", pause=0.55)
        t = shot_ocr(s, f"menu_d{n+1}", prefix="e2e_boot")
    if looks_firmware_setup(t) or (
        "firmware setup" in t and "select language" in t
    ):
        print("OVERSHOT_FIRMWARE_UP", flush=True)
        key(s, "up", pause=0.5)
        t = shot_ocr(s, "menu_up", prefix="e2e_boot")
    print("ENTER_DVD", flush=True)
    key(s, "ret", pause=3.0)

    grub_done = False
    splash_saved = False

    def on_frame(sock, text, i):
        nonlocal grub_done, splash_saved, s
        s = sock
        cur_png = f"/tmp/e2e_boot_p{i}.png"
        if ("firmware" in text and "select language" in text) or (
            "select language" in text and "device manager" in text
        ):
            print("MISSED_DVD_FIRMWARE", flush=True)
            raise SystemExit(3)
        if "please unlock" in text or "passphrase for" in text:
            print("DISK_BOOT_NOT_DVD", flush=True)
            raise SystemExit(4)
        if "grub>" in text or "bash-like line editing" in text:
            print("DISK_GRUB_PROMPT_NOT_LIVE", flush=True)
            raise SystemExit(4)
        if "busybox" in text or "(initramfs)" in text:
            print("BUSYBOX_FAIL", flush=True)
            raise SystemExit(5)

        # OCR often mangles the theme footer ("Live, Boot Menu" → "live, boot nae")
        # and may miss "enter: boot". Match broadly; hotkey 'l' boots the Installer entry.
        grubish = any(
            x in text
            for x in (
                "marvinos installer",
                "enter: boot",
                "fail-safe",
                "utilities",
                "boot menu",
                "live, boot",
                "live boot",
                "cmd-line",
                "cmd line",
                "gnu grub",
            )
        )
        if not grub_done and grubish:
            if "welcome to the calamares" not in text:
                save_phase_shot(cur_png, "02_live_grub_menu.png")
                print("LIVE_GRUB_ENTER", flush=True)
                # Do NOT edit the GRUB cmdline here. Typing marvinos.skip_luks_wipe
                # via QMP corrupted the line (spaces mid-token → "can't find command")
                # and stalled boot. Wipe skip is planted in the live session via
                # /tmp/marvinos-skip-luks-wipe + sticky pref (e2e-calamares-full).
                key(s, "ret", pause=1.5)
                grub_done = True
                return s

        if grub_done and not splash_saved and not is_ready(text):
            # Capture Plymouth live boot splash (blue MarvinOS splash) once it appears
            if "marvinos" in text or (i >= 3 and "enter: boot" not in text and "fail-safe" not in text):
                save_phase_shot(cur_png, "03_live_plymouth_splash.png")
                splash_saved = True

        if is_ready(text):
            save_phase_shot(cur_png, "04_live_calamares_welcome.png")
            print("LIVE_READY", flush=True)
            Path("/tmp/E2E_LIVE_DESKTOP").write_text(text[:800])
            raise SystemExit(0)
        return s

    def on_stuck(sock, text, i):
        nonlocal s
        s = sock
        print("BOOT_STUCK_RECOVER", flush=True)
        if "type to search" in text or "type tosearch" in text:
            key(s, "esc", pause=0.5)
        if any(
            x in text
            for x in (
                "enter: boot",
                "fail-safe",
                "gnu grub",
                "boot menu",
                "live, boot",
                "live boot",
                "cmd-line",
            )
        ):
            # Plain Enter only — wipe skip is planted in-session, not via GRUB edit.
            key(s, "ret", pause=1.5)
        if is_ready(text):
            print("LIVE_READY_ON_STUCK", flush=True)
            Path("/tmp/E2E_LIVE_DESKTOP").write_text(text[:800])
            raise SystemExit(0)
        return s

    try:
        poll(
            sock=s,
            interval_secs=5.0,
            stuck_secs=60,
            max_iters=180,
            prefix="e2e_boot",
            on_frame=on_frame,
            on_stuck=on_stuck,
        )
    except SystemExit as e:
        if e.code in (0, None):
            return
        raise


if __name__ == "__main__":
    main()
