# Write installer UI choices to files for shell helpers. Never raise.
import os

import libcalamares

pretty_name = "Export MarvinOS installer choices"


def run():
    try:
        os.makedirs("/var/lib/marvinos", exist_ok=True)
        gs = libcalamares.globalstorage
        ids = gs.value("packagechooser_packagechooser")
        if ids is None:
            ids = gs.value("packagechooser") or ""
        if isinstance(ids, (list, tuple)):
            text = ",".join(str(x) for x in ids)
        else:
            text = str(ids or "")
        with open("/var/lib/marvinos/packagechooser-ids", "w", encoding="utf-8") as f:
            f.write(text.strip() + "\n")
        if "luks-wipe" in text:
            with open("/var/lib/marvinos/luks-wipe.pref", "w", encoding="utf-8") as f:
                f.write("wipe\n")
    except Exception as exc:  # noqa: BLE001
        try:
            libcalamares.utils.warning("marvinos-export-choices: {}".format(exc))
        except Exception:
            pass
    return None
