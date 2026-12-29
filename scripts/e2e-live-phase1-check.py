#!/usr/bin/env python3
"""Live ISO phase-one checks via QMP terminal. No SSH (live SSH stays closed)."""
from __future__ import annotations

import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from e2e_qmp_poller import connect, qmp, shot_ocr  # noqa: E402

# Reuse proven type_text mapping from Calamares driver.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import importlib.util

_cal = Path(__file__).resolve().parent / "e2e-calamares-full.py"
spec = importlib.util.spec_from_file_location("e2e_calamares_full", _cal)
cal = importlib.util.module_from_spec(spec)
assert spec.loader is not None
spec.loader.exec_module(cal)

SHOT_DIR = Path(os.environ.get("E2E_SHOT_DIR", "/tmp/e2e_shots_live"))


def key(s, *codes, pause=0.12):
    qmp(s, "send-key", {"keys": [{"type": "qcode", "data": x} for x in codes]})
    time.sleep(pause)


def save(src: str, name: str) -> None:
    SHOT_DIR.mkdir(parents=True, exist_ok=True)
    png = Path(src if src.endswith(".png") else src + ".png")
    if png.is_file():
        (SHOT_DIR / name).write_bytes(png.read_bytes())


def main() -> int:
    s = connect()
    # Calamares Welcome language combo eats typed keys. Cancel installer first.
    key(s, "esc")
    cal.abs_click(s, 90, 72)  # fullscreen logo focus
    key(s, "alt", "c")
    time.sleep(0.8)
    key(s, "ret")  # confirm quit if a dialog is focused
    time.sleep(1.0)
    key(s, "esc")
    key(s, "alt", "f2")
    time.sleep(0.8)
    cal.type_text(s, "gnome-terminal")
    key(s, "ret")
    time.sleep(2.5)
    text = shot_ocr(s, "live_term", prefix="live")
    save("/tmp/live_live_term.png", "05_live_terminal.png")
    print("TERM_OCR", text[:400], flush=True)

    cmds = [
        "sudo nft list chain inet marvinos input",
        "systemctl is-active nftables",
        "systemctl is-active marvinos-firewall",
        "fwupdmgr get-devices --no-unreported-check",
        "systemctl is-active ssh",
        "echo LIVECHECK_DONE",
    ]
    for i, cmd in enumerate(cmds, 1):
        cal.type_text(s, cmd)
        key(s, "ret")
        time.sleep(2.5 if "fwupdmgr" in cmd else 1.2)
        text = shot_ocr(s, f"cmd{i}", prefix="live")
        save(f"/tmp/live_cmd{i}.png", f"05_live_cmd{i}.png")
        print(f"CMD{i}", cmd, flush=True)
        print(text, flush=True)
        print("---", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
