#!/bin/bash
# Plymouth ceratopsian splash text for MarvinOS:
#   inject    — live ISO: "Please wait. The installer is loading."
#   strip     — remove any MarvinOS-injected wait/boot text block
#   installed — strip installer text; leave logo-only (setup/LUKS use
#               plymouth display-message overlays instead)
#
# Calamares marvinos-rebuild-initramfs must call "installed" on the target
# before update-initramfs so installed boots/shutdowns stay clean.
set -euo pipefail

MARKER_INSTALL='# MarvinOS installer-loading wait message'
MARKER_INSTALLED='# MarvinOS installed-system splash (logo only; no installer wait)'
MODE="${1:-inject}"

SCRIPTS=(
  /usr/share/plymouth/themes/ceratopsian/ceratopsian.script
  /usr/share/plymouth/themes/debian-theme/debian-theme.script
  /usr/share/plymouth/themes/debian-theme/ceratopsian.script
)

strip_script() {
  local script="$1" root="${2:-}"
  local path="${root}${script}"
  [[ -f "${path}" ]] || return 0
  # Also remove the plain installer string if an older inject lacked the marker.
  if ! grep -qE "MarvinOS installer-loading|Please wait\. The installer is loading\.|MarvinOS installed-system splash" "${path}"; then
    return 0
  fi
  python3 - "${path}" <<'PY'
import re
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8", errors="replace").read()
lines = text.splitlines(keepends=True)
out = []
i = 0
markers = (
    "# MarvinOS installer-loading wait message",
    "# MarvinOS installed-system splash",
)
while i < len(lines):
    line = lines[i]
    if any(m in line for m in markers):
        i += 1
        while i < len(lines):
            s = lines[i].lstrip()
            if (
                s.startswith("wait_")
                or s.startswith("boot_")
                or s.startswith("# Centered horizontally")
                or s.startswith("# MarvinOS installer-loading")
                or s.startswith("# MarvinOS installed-system")
                or s.startswith("# Logo-only")
            ):
                i += 1
                continue
            if lines[i].strip() == "":
                i += 1
            break
        continue
    # Orphan installer wait block without marker (older ISOs / partial edits)
    if "Please wait. The installer is loading." in line:
        i += 1
        while i < len(lines) and re.match(
            r"^wait_(msg|scale|sprite)\b", lines[i].lstrip()
        ):
            i += 1
        continue
    out.append(line)
    i += 1
open(path, "w", encoding="utf-8").write("".join(out))
print(f"marvinos: stripped plymouth installer/wait text from {path}")
PY
}

inject_installer() {
  local script="$1"
  [[ -f "${script}" ]] || return 0
  if grep -qF "${MARKER_INSTALL}" "${script}"; then
    echo "marvinos: plymouth installer wait message already in ${script}"
    return 0
  fi
  python3 - "${script}" <<'PY'
import sys

path = sys.argv[1]
marker = "# MarvinOS installer-loading wait message"
snippet = """
# MarvinOS installer-loading wait message
# Centered horizontally; vertical center of glyphs on the 25% line from top.
wait_msg = Image.Text(\"Please wait. The installer is loading.\", 1.0, 1.0, 1.0);
wait_scale = (Window.GetHeight() * 0.032) / wait_msg.GetHeight();
wait_msg = wait_msg.Scale(wait_msg.GetWidth() * wait_scale, wait_msg.GetHeight() * wait_scale);
wait_sprite = Sprite(wait_msg);
wait_sprite.SetPosition(Window.GetWidth() / 2 - wait_msg.GetWidth() / 2, Window.GetHeight() * 0.25 - wait_msg.GetHeight() / 2, 10);
"""
text = open(path, encoding="utf-8", errors="replace").read()
if marker in text:
    print(f"marvinos: skip (marker present): {path}")
    sys.exit(0)
needle = "logo_sprite.SetPosition"
idx = text.find(needle)
if idx < 0:
    print(f"marvinos: WARNING no logo_sprite.SetPosition in {path}; appending", file=sys.stderr)
    open(path, "a", encoding="utf-8").write(snippet)
    print(f"marvinos: appended plymouth installer wait message to {path}")
    sys.exit(0)
nl = text.find("\n", idx)
if nl < 0:
    nl = len(text)
text = text[: nl + 1] + snippet + text[nl + 1 :]
open(path, "w", encoding="utf-8").write(text)
print(f"marvinos: injected plymouth installer wait message into {path}")
PY
}

mark_installed() {
  local script="$1" root="${2:-}"
  local path="${root}${script}"
  [[ -f "${path}" ]] || return 0
  if grep -qF "${MARKER_INSTALLED}" "${path}"; then
    return 0
  fi
  # Tiny marker only — no static boot/shutdown slogan (setup + LUKS use
  # plymouth display-message; logo remains the visual).
  printf '\n%s\n# Logo-only installed splash (no installer wait text).\n' \
    "${MARKER_INSTALLED}" >>"${path}"
  echo "marvinos: marked installed plymouth splash in ${path}"
}

if [[ "${MODE}" == "strip" ]]; then
  ROOT="${2:-}"
  for dest in "${SCRIPTS[@]}"; do
    strip_script "${dest}" "${ROOT}"
  done
  exit 0
fi

if [[ "${MODE}" == "installed" ]]; then
  ROOT="${2:-}"
  for dest in "${SCRIPTS[@]}"; do
    strip_script "${dest}" "${ROOT}"
    mark_installed "${dest}" "${ROOT}"
  done
  # Defense: any leftover plain string
  for dest in "${SCRIPTS[@]}"; do
    path="${ROOT}${dest}"
    [[ -f "${path}" ]] || continue
    if grep -qF 'Please wait. The installer is loading.' "${path}"; then
      echo "marvinos: ERROR installer wait text still in ${path}" >&2
      exit 1
    fi
  done
  exit 0
fi

for dest in "${SCRIPTS[@]}"; do
  inject_installer "${dest}"
done
