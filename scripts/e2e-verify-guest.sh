#!/usr/bin/env bash
# Assert installed MarvinOS guest health over SSH.
# Mirrors AGENTS.md "Post-install health checks" (A–H) — keep in sync.
set -euo pipefail

HOST="${E2E_GUEST_HOST:-10.9.0.153}"
USER="${E2E_GUEST_USER:-marvin}"
PASS="${E2E_GUEST_PASS:-Abc12345}"
REPORT="${1:-/tmp/e2e-guest-verify.txt}"

: >"${REPORT}"
pass=0
fail=0
warn=0

note() { printf '%s\n' "$*" | tee -a "${REPORT}"; }
ok() { note "PASS: $*"; pass=$((pass + 1)); }
bad() { note "FAIL: $*"; fail=$((fail + 1)); }
wrn() { note "WARN: $*"; warn=$((warn + 1)); }

ssh-keygen -f "${HOME}/.ssh/known_hosts" -R "${HOST}" >/dev/null 2>&1 || true

for _ in $(seq 1 30); do
  ping -c1 -W2 "${HOST}" >/dev/null 2>&1 && break
  sleep 2
done
if ! ping -c1 -W2 "${HOST}" >/dev/null 2>&1; then
  bad "guest ${HOST} not reachable"
  note "SUMMARY pass=${pass} fail=${fail} warn=${warn}"
  exit 2
fi

REMOTE_SCRIPT=$(mktemp)
cat >"${REMOTE_SCRIPT}" <<'EOS'
set +e
echo "HOSTNAME=$(hostname)"
echo "DEB=$(dpkg-query -W -f='${Version}' marvinos-desktop 2>/dev/null)"

# A — Markers
echo "SETUP_COMPLETED=$([ -f /var/lib/marvinos/setup-completed ] && echo yes || echo no)"
echo "NEEDS_SETUP=$([ -e /var/lib/marvinos/needs-setup ] && echo yes || echo no)"
echo "PHASE=$(cat /var/lib/marvinos/auto-setup.phase 2>/dev/null | tr '\n' ' ')"
echo "OFFLINE_MARKER=$([ -f /var/lib/marvinos/offline-bundle-installed ] && echo yes || echo no)"
if [ -f /var/lib/marvinos/offline-bundle-installed ]; then
  echo "OFFLINE_CONTENTS=$(tr '\n' '|' </var/lib/marvinos/offline-bundle-installed)"
fi

# B — Package + mode + install profile / SSH
echo "MODE=$(grep -E '^MARVINOS_MODE=' /etc/marvinos/system.env 2>/dev/null | head -1)"
# Do not default missing file to desktop — that hid apply-install-profile skips.
if [[ -f /var/lib/marvinos/install-profile ]]; then
  echo "INSTALL_PROFILE=$(tr -d '[:space:]' </var/lib/marvinos/install-profile)"
else
  echo "INSTALL_PROFILE=missing"
fi
echo "PROFILE_RAN=$([ -f /var/log/marvinos/apply-install-profile.ran ] && echo yes || echo no)"
echo "PLANT_RAN=$([ -f /var/log/marvinos/plant-extras-ids.ran ] && echo yes || echo no)"
echo "HEADLESS_MARKER=$([ -f /var/lib/marvinos/headless ] && echo yes || echo no)"
echo "EXTRAS_IDS=$(tr -d '[:space:]' </var/lib/marvinos/packagechooser-ids 2>/dev/null || true)"
echo "SSH_ACTIVE=$(systemctl is-active ssh 2>/dev/null || systemctl is-active ssh.service 2>/dev/null)"
echo "SSH_ENABLED=$(systemctl is-enabled ssh 2>/dev/null || systemctl is-enabled ssh.service 2>/dev/null)"
echo "FAIL2BAN_ACTIVE=$(systemctl is-active fail2ban 2>/dev/null || systemctl is-active fail2ban.service 2>/dev/null)"
echo "FAIL2BAN_ENABLED=$(systemctl is-enabled fail2ban 2>/dev/null || true)"
echo "GDM_ENABLED=$(systemctl is-enabled gdm3 2>/dev/null || systemctl is-enabled gdm 2>/dev/null || echo absent)"
echo "DEFAULT_TARGET=$(systemctl get-default 2>/dev/null)"
echo "GNOME_SHELL_PKG=$(dpkg-query -W -f='${Status}' gnome-shell 2>/dev/null | awk '{print $3}')"
echo "GNOME_ACCESSORIES=$(dpkg-query -W -f='${Package} ' gnome-characters gnome-clocks gnome-calendar 2>/dev/null | tr -d '\n')"
echo "AIFS_LIST=$([ -f /etc/apt/sources.list.d/marvinos-aifs.list ] && echo yes || echo no)"
echo "AIFS_LIST_DISABLED=$([ -f /etc/apt/sources.list.d/marvinos-aifs.list.disabled ] && echo yes || echo no)"
echo "AIFS_KEY=$([ -f /usr/share/keyrings/marvinos-aifs.gpg ] && echo yes || echo no)"

# C — systemd
echo "TARGET=$(systemctl is-active marvinos.target 2>/dev/null)"
for u in marvinos-file-api marvinos-qdrant marvinos-peer-gateway marvinos-web \
         marvinos-whisper marvinos-tts ollama; do
  echo "UNIT_${u}=$(systemctl is-active "$u" 2>/dev/null)"
done
echo "FAILED_UNITS=$(systemctl --failed --no-legend 'marvinos*' 'ollama*' 2>/dev/null | awk '{print $1}' | paste -sd, -)"

# D — API / backends
echo "HEALTH=$(curl -sS --max-time 5 --unix-socket /run/marvinos/file-api.sock http://localhost/health 2>/dev/null | tr '\n' ' ')"
echo "OLLAMA_TAGS=$(curl -sS --max-time 5 http://127.0.0.1:11434/api/tags 2>/dev/null | tr '\n' ' ' | head -c 800)"
echo "OLLAMA_LIST=$(ollama list 2>/dev/null | awk 'NR>1{print $1}' | paste -sd, -)"
echo "MODELS_OWNER=$(stat -c '%U:%G:%a' /var/lib/marvinos/ollama/models 2>/dev/null)"
echo "BLOBS_OWNER=$(stat -c '%U:%G:%a' /var/lib/marvinos/ollama/models/blobs 2>/dev/null)"
echo "MODEL_BYTES=$(du -sb /var/lib/marvinos/ollama/models 2>/dev/null | awk '{print $1}')"
echo "PULL_LINES=$(grep -cE '-> ollama pull' /var/log/marvinos-auto-setup.log 2>/dev/null || echo 0)"
echo "SKIP_LINES=$(grep -cE 'already present' /var/log/marvinos-auto-setup.log 2>/dev/null || echo 0)"
echo "OFFLINE_READY=$(grep -E 'offline models ready|ensure_offline_ollama_models: ready' /var/log/marvinos-auto-setup.log 2>/dev/null | tail -3 | tr '\n' ';')"
echo "PLANT_LOG=$([ -f /var/log/marvinos/offline-bundle.log ] && echo yes || echo no)"
if [ -f /var/log/marvinos/offline-bundle.log ]; then
  echo "PLANT_TAIL=$(tail -8 /var/log/marvinos/offline-bundle.log | tr '\n' ';')"
fi
echo "REBOOT_HELPER=$(grep -cE '^[[:space:]]*eject ' /usr/sbin/marvinos-reboot-after-install 2>/dev/null || echo 0)"
echo "KEEP_MSG=$(grep -cE 'Keep install media|Safe to remove install media' /usr/sbin/marvinos-auto-setup 2>/dev/null || echo 0)"

# E — GPU
echo "NVIDIA_SMI=$(nvidia-smi -L 2>/dev/null | head -3 | tr '\n' '|')"
echo "WHISPER_DEVICE=$(grep -E '^MARVINOS_WHISPER_DEVICE=' /etc/marvinos/system.env 2>/dev/null | head -1)"

# F — UX leftovers
echo "OS_NAME=$(. /etc/os-release; echo ${NAME})"
echo "OS_ID=$(. /etc/os-release; echo ${ID})"
echo "CREDITS=$([ -f /usr/share/doc/marvinos/CREDITS ] || [ -f /usr/share/marvinos/CREDITS.md ] && echo yes || echo no)"
echo "INSTALLER_DESKTOP=$(find /usr/share/applications /etc/skel/Desktop /home/*/Desktop /home/*/.local/share/applications -maxdepth 1 \( -iname '*install*marvinos*' -o -iname '*calamares*' \) 2>/dev/null | tr '\n' '|')"
echo "MICROCODE=$(dpkg-query -W -f='${Package} ' intel-microcode amd64-microcode 2>/dev/null)"
echo "COMPONENTS=$(grep -E '^(pip-wheels|ollama|qdrant|vision|whisper|nvidia)' /var/lib/marvinos/offline-bundle-installed 2>/dev/null | tr '\n' ',')"

# G — auto-setup log sanity
echo "SETUP_EXIT=$(grep -E 'marvinos-setup exit=' /var/log/marvinos-auto-setup.log 2>/dev/null | tail -1 | tr '\n' ' ')"
echo "SETUP_OK=$(grep -cE 'install-systemd complete|setup OK|third reboot' /var/log/marvinos-auto-setup.log 2>/dev/null || echo 0)"

# H — No Debian logos / branding in live paths users see
echo "VENDOR_ALT=$(readlink -f /etc/alternatives/vendor-logos 2>/dev/null)"
echo "VENDOR_LOGO_SIZE=$(stat -c %s /usr/share/images/vendor-logos/logo-text-version-64.png 2>/dev/null)"
echo "LOGIN_BG_ALT=$(readlink -f /etc/alternatives/desktop-login-background 2>/dev/null)"
echo "DESKTOP_BG_ALT=$(readlink -f /etc/alternatives/desktop-background 2>/dev/null)"
# Strings that must NOT appear in active vendor / login / default wallpaper assets
echo "DEBIAN_STRINGS=$(
  {
    strings /usr/share/images/vendor-logos/logo-text-version-64.png 2>/dev/null
    strings /usr/share/images/vendor-logos/logo-64.png 2>/dev/null
    strings /usr/share/desktop-base/debian-logos/logo-text-version-64.png 2>/dev/null
    # Active login background (follow alternatives)
    f=$(readlink -f /etc/alternatives/desktop-login-background 2>/dev/null)
    [ -n "$f" ] && strings "$f" 2>/dev/null
    # Ceratopsian login if still present as files
    strings /usr/share/desktop-base/ceratopsian-theme/login/background.svg 2>/dev/null | head -c 200000
  } | grep -aiE 'debian[[:space:]]*13|debian swirl|Debian' | head -20 | tr '\n' '|'
)"
echo "GDM_LOGO=$(grep -E '^logo=' /etc/gdm3/greeter.dconf-defaults 2>/dev/null | head -1)"
echo "GDM_BG=$(grep -E 'picture-uri' /etc/dconf/db/gdm.d/* 2>/dev/null | head -3 | tr '\n' '|')"
EOS

SSHPASS="${PASS}" sshpass -e scp -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20 \
  "${REMOTE_SCRIPT}" "${USER}@${HOST}:/tmp/e2e-guest-probe.sh" >/dev/null 2>&1 || true
OUT="$(
  sshpass -p "${PASS}" ssh -o StrictHostKeyChecking=accept-new -o ConnectTimeout=20 \
    "${USER}@${HOST}" "echo ${PASS} | sudo -S bash /tmp/e2e-guest-probe.sh" 2>/dev/null | grep -v '^\[sudo\]' || true
)"
rm -f "${REMOTE_SCRIPT}"

note "=== guest probe ${HOST} ==="
note "${OUT}"

# A
echo "${OUT}" | grep -q 'SETUP_COMPLETED=yes' && ok "A setup-completed present" || bad "A setup-completed missing"
echo "${OUT}" | grep -q 'NEEDS_SETUP=yes' && bad "A needs-setup still present" || ok "A needs-setup absent"
echo "${OUT}" | grep -q 'OFFLINE_MARKER=yes' && ok "A offline-bundle-installed present" || bad "A offline-bundle-installed missing"

# B
echo "${OUT}" | grep -qE 'DEB=[0-9]' && ok "B marvinos-desktop installed" || bad "B marvinos-desktop missing"
echo "${OUT}" | grep -q 'AIFS_LIST=yes' && ok "B marvinos-aifs.list enabled" || bad "B marvinos-aifs.list missing/disabled"
echo "${OUT}" | grep -q 'AIFS_KEY=yes' && ok "B marvinos-aifs.gpg present" || bad "B marvinos-aifs.gpg missing"
MODE="$(echo "${OUT}" | sed -n 's/^MODE=//p' | tail -1)"
[[ "${MODE}" == *full* || "${MODE}" == *thin* ]] && ok "B ${MODE}" || wrn "B MARVINOS_MODE unexpected (${MODE})"
PROFILE="$(echo "${OUT}" | sed -n 's/^INSTALL_PROFILE=//p' | tr -d '[:space:]' | tail -1)"
PROFILE_RAN="$(echo "${OUT}" | sed -n 's/^PROFILE_RAN=//p' | tr -d '[:space:]' | tail -1)"
PLANT_RAN="$(echo "${OUT}" | sed -n 's/^PLANT_RAN=//p' | tr -d '[:space:]' | tail -1)"
DEFAULT_T="$(echo "${OUT}" | sed -n 's/^DEFAULT_TARGET=//p' | tr -d '[:space:]' | tail -1)"
SSH_EN="$(echo "${OUT}" | sed -n 's/^SSH_ENABLED=//p' | tr -d '[:space:]' | tail -1)"
F2B_EN="$(echo "${OUT}" | sed -n 's/^FAIL2BAN_ENABLED=//p' | tr -d '[:space:]' | tail -1)"
GDM_EN="$(echo "${OUT}" | sed -n 's/^GDM_ENABLED=//p' | tr -d '[:space:]' | tail -1)"
GNOME_ST="$(echo "${OUT}" | sed -n 's/^GNOME_SHELL_PKG=//p' | tr -d '[:space:]' | tail -1)"
ACCESSORIES="$(echo "${OUT}" | sed -n 's/^GNOME_ACCESSORIES=//p' | tail -1)"
EXTRAS="$(echo "${OUT}" | sed -n 's/^EXTRAS_IDS=//p' | tr -d '[:space:]' | tail -1)"
[[ "${PROFILE_RAN}" == "yes" ]] && ok "B apply-install-profile.ran present" || bad "B apply-install-profile never ran (no .ran marker)"
[[ "${PLANT_RAN}" == "yes" ]] && ok "B plant-extras-ids.ran present" || bad "B plant-extras-ids.ran missing"
[[ -n "${EXTRAS}" ]] && ok "B packagechooser-ids populated (${EXTRAS})" || bad "B packagechooser-ids empty (Extras GS propagation failed)"
EXPECTED_PROFILE="${E2E_EXPECTED_PROFILE:-}"
if [[ -n "${EXPECTED_PROFILE}" ]]; then
  [[ "${PROFILE}" == "${EXPECTED_PROFILE}" ]] \
    && ok "B install-profile matches expected (${EXPECTED_PROFILE})" \
    || bad "B install-profile=${PROFILE} != expected=${EXPECTED_PROFILE}"
fi
if [[ "${PROFILE}" == "missing" || -z "${PROFILE}" ]]; then
  bad "B install-profile missing (apply-install-profile did not write marker)"
elif [[ "${PROFILE}" == "headless" ]]; then
  ok "B install-profile=headless"
  echo "${DEFAULT_T}" | grep -q 'multi-user' && ok "B headless default multi-user.target" || bad "B headless default target=${DEFAULT_T}"
  echo "${SSH_EN}" | grep -qE 'enabled|static' && ok "B headless ssh enabled" || bad "B headless ssh not enabled (${SSH_EN})"
  echo "${F2B_EN}" | grep -qE 'enabled|static' && ok "B headless fail2ban enabled" || bad "B headless fail2ban not enabled (${F2B_EN})"
  echo "${GDM_EN}" | grep -qE 'masked|absent|disabled|not-found' && ok "B headless gdm not active unit (${GDM_EN})" || bad "B headless gdm still enabled (${GDM_EN})"
  [[ "${GNOME_ST}" != "installed" ]] && ok "B headless gnome-shell purged/absent" || bad "B headless gnome-shell still installed"
  [[ -z "${ACCESSORIES// }" ]] && ok "B headless no gnome-accessories pkgs" || wrn "B headless accessories still present: ${ACCESSORIES}"
else
  ok "B install-profile=${PROFILE}"
  echo "${DEFAULT_T}" | grep -q 'graphical' && ok "B desktop default graphical.target" || wrn "B desktop default target=${DEFAULT_T}"
  [[ "${GNOME_ST}" == "installed" ]] && ok "B desktop gnome-shell present" || bad "B desktop gnome-shell missing"
  # Desktop e2e must check Extras → OpenSSH (default off). If SSH reached here, expect enabled+fail2ban.
  echo "${SSH_EN}" | grep -qE 'enabled|static' && ok "B desktop ssh enabled (Extras ssh checked)" || wrn "B desktop ssh not enabled — enable Extras ssh for SSH e2e"
  if echo "${SSH_EN}" | grep -qE 'enabled|static'; then
    echo "${F2B_EN}" | grep -qE 'enabled|static' && ok "B desktop fail2ban enabled with ssh" || bad "B fail2ban missing while ssh enabled"
  fi
  if echo ",${EXTRAS}," | grep -q ',gnome-accessories,'; then
    echo "${ACCESSORIES}" | grep -q 'gnome-characters' && ok "B gnome-accessories packages present" || bad "B gnome-accessories selected but pkgs missing"
  else
    echo "${ACCESSORIES}" | grep -q 'gnome-characters' && wrn "B gnome-accessories pkgs present without Extras id" || ok "B gnome-accessories absent (default)"
  fi
fi

# C
echo "${OUT}" | grep -q 'TARGET=active' && ok "C marvinos.target active" || bad "C marvinos.target not active"
for u in marvinos-file-api marvinos-qdrant marvinos-peer-gateway marvinos-web \
         marvinos-whisper marvinos-tts ollama; do
  echo "${OUT}" | grep -q "UNIT_${u}=active" && ok "C ${u} active" || bad "C ${u} not active"
done
FAILED="$(echo "${OUT}" | sed -n 's/^FAILED_UNITS=//p' | tail -1)"
if [[ -z "${FAILED}" ]]; then
  ok "C no failed marvinos/ollama units"
else
  bad "C failed units: ${FAILED}"
fi

# D
HEALTH="$(echo "${OUT}" | sed -n 's/^HEALTH=//p' | tail -1)"
echo "${HEALTH}" | grep -qi 'status.*ok\|"status":"ok"' && ok "D file-api health ok" || bad "D file-api health bad (${HEALTH:0:120})"
echo "${OUT}" | grep -q 'qwen2.5:1.5b' && ok "D qwen2.5:1.5b listed" || bad "D qwen2.5:1.5b missing"
echo "${OUT}" | grep -q 'qwen2.5:7b' && ok "D qwen2.5:7b listed" || bad "D qwen2.5:7b missing"
echo "${OUT}" | grep -q 'qwen3-vl:4b' && ok "D qwen3-vl:4b listed" || bad "D qwen3-vl:4b missing"
echo "${OUT}" | grep -q 'qwen3-embedding:0.6b' && ok "D embedding model listed" || bad "D embedding model missing"
echo "${OUT}" | grep -q 'MODELS_OWNER=ollama:ollama:755' && ok "D models dir ollama:ollama 755" || wrn "D models ownership unexpected"
PULL="$(echo "${OUT}" | sed -n 's/^PULL_LINES=//p' | tr -d '[:space:]' | tail -1)"
SKIP="$(echo "${OUT}" | sed -n 's/^SKIP_LINES=//p' | tr -d '[:space:]' | tail -1)"
PULL="${PULL:-0}"; SKIP="${SKIP:-0}"
if [[ "${PULL}" == "0" && "${SKIP}" != "0" ]]; then
  ok "D no ollama pull; skip lines=${SKIP}"
elif [[ "${PULL}" == "0" ]]; then
  wrn "D no ollama pull lines (skip=${SKIP})"
else
  bad "D ollama pull occurred (${PULL} lines)"
fi
BYTES="$(echo "${OUT}" | sed -n 's/^MODEL_BYTES=//p' | tr -d '[:space:]' | tail -1)"
if [[ -n "${BYTES}" && "${BYTES}" =~ ^[0-9]+$ && "${BYTES}" -gt 5000000000 ]]; then
  ok "D models tree size ${BYTES} bytes"
else
  wrn "D models tree small or unknown (${BYTES:-unset})"
fi

# E
NVIDIA="$(echo "${OUT}" | sed -n 's/^NVIDIA_SMI=//p' | tail -1)"
if [[ -n "${NVIDIA}" ]]; then
  ok "E nvidia-smi sees GPU"
  echo "${OUT}" | grep -qi 'WHISPER_DEVICE=.*cuda' && ok "E Whisper device cuda" || wrn "E Whisper device not cuda"
else
  wrn "E no NVIDIA GPU reported (thin/CPU OK if intentional)"
fi

# F
echo "${OUT}" | grep -q 'OS_NAME=MarvinOS' && ok "F os-release NAME=MarvinOS" || bad "F os-release not MarvinOS"
echo "${OUT}" | grep -q 'OS_ID=marvinos' && ok "F os-release ID=marvinos" || bad "F os-release ID not marvinos"
echo "${OUT}" | grep -q 'CREDITS=yes' && ok "F CREDITS present" || bad "F CREDITS missing"
INST="$(echo "${OUT}" | sed -n 's/^INSTALLER_DESKTOP=//p' | tail -1)"
if [[ -z "${INST}" ]]; then
  ok "F Install MarvinOS / Calamares desktop entries purged"
else
  bad "F installer desktop leftovers: ${INST}"
fi
echo "${OUT}" | grep -qE 'MICROCODE=.*(intel-microcode|amd64-microcode)' && ok "F microcode packages present" || wrn "F microcode packages missing"
echo "${OUT}" | grep -q 'pip-wheels' && ok "F offline marker lists pip-wheels" || wrn "F pip-wheels not in offline marker"
EJECT="$(echo "${OUT}" | sed -n 's/^REBOOT_HELPER=//p' | tr -d '[:space:]' | tail -1)"
[[ "${EJECT:-1}" == "0" ]] && ok "F reboot-after-install does not eject" || wrn "F reboot helper still mentions eject"
KEEP="$(echo "${OUT}" | sed -n 's/^KEEP_MSG=//p' | tr -d '[:space:]' | tail -1)"
[[ "${KEEP:-0}" != "0" ]] && ok "F keep/safe-media strings present" || wrn "F keep/safe-media strings missing"

# G
SETUP_OK="$(echo "${OUT}" | sed -n 's/^SETUP_OK=//p' | tr -d '[:space:]' | tail -1)"
[[ "${SETUP_OK:-0}" != "0" ]] && ok "G auto-setup success signatures present" || wrn "G auto-setup success strings sparse"
echo "${OUT}" | grep -qE 'SETUP_EXIT=.*exit=0' && ok "G marvinos-setup exit=0" || wrn "G no clear exit=0 line in auto-setup log"

# H — Debian logos / branding
VENDOR_ALT="$(echo "${OUT}" | sed -n 's/^VENDOR_ALT=//p' | tail -1)"
echo "${VENDOR_ALT}" | grep -q 'marvinos-logos' && ok "H vendor-logos → marvinos-logos" || bad "H vendor-logos not marvinos (${VENDOR_ALT})"
LOGIN_BG="$(echo "${OUT}" | sed -n 's/^LOGIN_BG_ALT=//p' | tail -1)"
echo "${LOGIN_BG}" | grep -qi 'marvinos' && ok "H login background → MarvinOS" || bad "H login background still Debian (${LOGIN_BG})"
DESKTOP_BG="$(echo "${OUT}" | sed -n 's/^DESKTOP_BG_ALT=//p' | tail -1)"
echo "${DESKTOP_BG}" | grep -qi 'marvinos' && ok "H desktop-background → MarvinOS" || wrn "H desktop-background not MarvinOS (${DESKTOP_BG})"
DEBIAN_STR="$(echo "${OUT}" | sed -n 's/^DEBIAN_STRINGS=//p' | tail -1)"
if [[ -z "${DEBIAN_STR}" ]]; then
  ok "H no 'debian'/'debian 13' strings in vendor/login assets"
else
  bad "H Debian branding strings still present: ${DEBIAN_STR:0:200}"
fi
if [[ "${PROFILE}" == "headless" ]]; then
  ok "H headless — GDM greeter/dconf absent by design"
else
  echo "${OUT}" | grep -q "GDM_LOGO=logo='/usr/share/images/vendor-logos/logo-text-version-64.png'" \
    && ok "H GDM greeter logo path is vendor-logos" || wrn "H GDM logo path unexpected"
  echo "${OUT}" | grep -qi 'GDM_BG=.*marvinos' && ok "H GDM dconf background MarvinOS" || wrn "H GDM dconf background not clearly MarvinOS"
fi

note "SUMMARY pass=${pass} fail=${fail} warn=${warn}"
[[ "${fail}" -eq 0 ]]
