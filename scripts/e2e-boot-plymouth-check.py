#!/usr/bin/env python3
"""Boot VM100 from DVD and capture the blue Plymouth splash for branding check.

Does not run Calamares. Stops after capturing splash frames (or live desktop).
Exit 0 if OCR never sees debian 13 on splash/grub and at least one splash-ish
frame was saved; exit 2 if debian 13 appears; exit 1 on boot failure.
"""
from __future__ import annotations

import shutil
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from e2e_qmp_poller import connect, qmp, reconnect, shot_ocr  # noqa: E402

OUT = Path("/tmp/marvinos-plymouth-check")
PREFIX = "ply_chk"


def key(s, *codes, pause=0.15):
    qmp(s, "send-key", {"keys": [{"type": "qcode", "data": x} for x in codes]})
    time.sleep(pause)


def looks_dvd(text: str) -> bool:
    return any(
        x in text
        for x in ("dud-rom", "dvd-rom", "cdrom", "cd/dvd", "qemu dvd", "cd/dvd rom")
    )


def looks_firmware(text: str) -> bool:
    return ("select language" in text and "device manager" in text) or (
        "boot maintenance" in text and "select language" in text
    )


def looks_grub(text: str) -> bool:
    # Live ISO menu only — bare "gnu grub" / grub> is the broken *disk* stub.
    if "grub>" in text or "bash-like line editing" in text:
        return False
    return any(
        x in text
        for x in ("marvinos installer", "enter: boot", "fail-safe", "utilities")
    )


def looks_live(text: str) -> bool:
    return any(
        x in text
        for x in (
            "activities",
            "type to search",
            "install marvinos",
            "welcome to the calamares",
            "calamares installer",
        )
    )


def looks_disk(text: str) -> bool:
    return any(x in text for x in ("please unlock", "passphrase for", "cryptsetup"))


def has_debian13(text: str) -> bool:
    t = text.lower()
    if "debian 13" in t or "debian13" in t:
        return True
    # OCR often splits: "debian" near "13" on splash
    if "debian" in t and "13" in t:
        return True
    return False


def save_shot(s, tag: str) -> Path:
    OUT.mkdir(parents=True, exist_ok=True)
    path = f"/tmp/{PREFIX}_{tag}"
    qmp(s, "screendump", {"filename": f"{path}.ppm"})
    time.sleep(0.25)
    import subprocess

    subprocess.run(["convert", f"{path}.ppm", f"{path}.png"], check=False)
    dest = OUT / f"{tag}.png"
    if Path(f"{path}.png").is_file():
        shutil.copy(f"{path}.png", dest)
    return dest


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)

    s = connect()
    print("SYSTEM_RESET", flush=True)
    qmp(s, "system_reset")
    time.sleep(3)
    s = reconnect(s)

    for i in range(45):
        time.sleep(1)
        t = shot_ocr(s, f"fb{i}", prefix=PREFIX)
        if "guest has not initialized" in t or not t.strip():
            continue
        break
    else:
        raise SystemExit("no framebuffer")

    print("ESC_BOOT_MENU", flush=True)
    key(s, "esc", pause=1.2)
    t = ""
    for attempt in range(12):
        t = shot_ocr(s, f"menu0_{attempt}", prefix=PREFIX)
        save_shot(s, f"menu0_{attempt}")
        if "please select boot device" in t or (
            looks_dvd(t) and ("harddisk" in t or "hard disk" in t or "firmware" in t)
        ):
            break
        # Esc too early / menu not painted yet
        time.sleep(0.8)
        if attempt in (3, 7):
            key(s, "esc", pause=1.0)
    else:
        print(f"NO_BOOT_MENU: {t[:200]}", flush=True)
        raise SystemExit(1)

    # OVMF order varies. With an installed EFI "MarvinOS" entry it is often:
    #   MarvinOS → UEFI HARDDISK → UEFI DVD-ROM → Firmware Setup
    # Without that entry: Hard Disk → DVD-ROM → Firmware (Down×1).
    # Whole-menu OCR lists every row — use entry-count heuristic for Downs.
    downs = 1
    # OCR often mangles the EFI label to "marv inds" / "mary ind" / "marvinos".
    has_marvinos_efi = any(
        x in t for x in ("marvinos", "marv ind", "mary ind", "marvinds", "marv in")
    )
    if has_marvinos_efi and ("harddisk" in t or "hard disk" in t) and looks_dvd(t):
        downs = 2
        print("MENU_HAS_MARVINOS_EFI_ENTRY using Down×2 for DVD", flush=True)
    else:
        print("MENU_DEFAULT using Down×1 for DVD", flush=True)
    for n in range(downs):
        key(s, "down", pause=0.55)
        t = shot_ocr(s, f"menu_d{n+1}", prefix=PREFIX)
        save_shot(s, f"menu_d{n+1}")
    if looks_firmware(t) or ("firmware setup" in t and "select language" in t):
        print("OVERSHOT_FIRMWARE_UP", flush=True)
        key(s, "up", pause=0.5)
        t = shot_ocr(s, "menu_up", prefix=PREFIX)
        save_shot(s, "menu_up")
    if not looks_dvd(t):
        print(f"NO_DVD_IN_MENU: {t[:200]}", flush=True)
        save_shot(s, "no_dvd")
        raise SystemExit(1)

    print("ENTER_DVD", flush=True)
    key(s, "ret", pause=3.0)

    grub_done = False
    splash_frames = 0
    debian_hit = None

    for i in range(90):
        time.sleep(2)
        tag = f"boot{i:02d}"
        t = shot_ocr(s, tag, prefix=PREFIX)
        save_shot(s, tag)

        if looks_firmware(t):
            print("MISSED_DVD_FIRMWARE", flush=True)
            raise SystemExit(1)
        if looks_disk(t):
            print("DISK_BOOT_NOT_DVD", flush=True)
            raise SystemExit(1)
        if "grub>" in t or "bash-like line editing" in t:
            print("DISK_GRUB_PROMPT_NOT_LIVE", flush=True)
            raise SystemExit(1)
        if "busybox" in t or "(initramfs)" in t:
            print("BUSYBOX_FAIL", flush=True)
            raise SystemExit(1)

        if has_debian13(t):
            debian_hit = tag
            print(f"DEBIAN13_OCR on {tag}: {t[:200]}", flush=True)
            # Keep collecting a few more frames for evidence, then fail.

        if not grub_done and looks_grub(t):
            print("LIVE_GRUB_ENTER", flush=True)
            key(s, "ret", pause=1.0)
            grub_done = True
            continue

        # Post-GRUB: quiet splash is often nearly blank OCR (blue bg + corner logo).
        if grub_done and not looks_live(t) and not looks_grub(t):
            splash_frames += 1
            print(f"SPLASH_CANDIDATE {tag} frames={splash_frames}", flush=True)
            if splash_frames >= 4:
                # Hold a bit longer for a clear frame, then stop.
                time.sleep(1)
                save_shot(s, "splash_final")
                shot_ocr(s, "splash_final", prefix=PREFIX)
                break

        if looks_live(t):
            print("REACHED_LIVE", flush=True)
            save_shot(s, "live")
            break
    else:
        print("TIMEOUT", flush=True)
        raise SystemExit(1)

    print(f"FRAMES_IN {OUT}", flush=True)
    if debian_hit:
        print(f"FAIL debian 13 OCR at {debian_hit}", flush=True)
        raise SystemExit(2)
    if splash_frames < 1 and not looks_live(t):
        print("FAIL no splash/live frames captured", flush=True)
        raise SystemExit(1)
    print("PASS no debian 13 OCR on boot path; inspect PNGs visually", flush=True)
    raise SystemExit(0)


if __name__ == "__main__":
    main()
