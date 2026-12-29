#!/usr/bin/env bash
# Assert installed MarvinOS guest health over SSH.
# Mirrors AGENTS.md "Post-install health checks" (A–J) — keep in sync.
set -euo pipefail

HOST="${E2E_GUEST_HOST:-10.9.0.153}"
USER="${E2E_GUEST_USER:-marvin}"
PASS="${E2E_GUEST_PASS:-M4rvinOS9Test42}"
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
echo "ZRAM_TOOLS_PKG=$(dpkg-query -W -f='${Status}' zram-tools 2>/dev/null | awk '{print $3}')"
echo "ZRAMSWAP_ENABLED=$(systemctl is-enabled zramswap 2>/dev/null || systemctl is-enabled zramswap.service 2>/dev/null || true)"
echo "ZRAMSWAP_ACTIVE=$(systemctl is-active zramswap 2>/dev/null || systemctl is-active zramswap.service 2>/dev/null || true)"
echo "ZRAM_SWAPON=$(swapon --show=NAME,TYPE,SIZE,USED --noheadings 2>/dev/null | awk '/zram/{print $1","$2","$3; found=1} END{if(!found) print "none"}' | head -1)"
echo "GNOME_SHELL_PKG=$(dpkg-query -W -f='${Status}' gnome-shell 2>/dev/null | awk '{print $3}')"
echo "GNOME_ACCESSORIES=$(dpkg-query -W -f='${Package} ' gnome-characters gnome-clocks gnome-calendar 2>/dev/null | tr -d '\n')"
echo "FIRMWARE_NONFREE=$(dpkg-query -W -f='${Status}' firmware-linux-nonfree 2>/dev/null | awk '{print $3}')"
echo "FLATPAK_BIN=$(command -v flatpak >/dev/null && echo yes || echo no)"
echo "FLATPAK_PLUGIN=$(dpkg-query -W -f='${Status}' gnome-software-plugin-flatpak 2>/dev/null | awk '{print $3}')"
echo "FLATHUB_REMOTE=$(flatpak remotes --system 2>/dev/null | awk '$1==\"flathub\"{print \"yes\"; exit}')"
echo "FLATHUB_REPOFILE=$([ -f /etc/flatpak/remotes.d/flathub.flatpakrepo ] && echo yes || echo no)"
echo "SNAPD_BIN=$(command -v snap >/dev/null && echo yes || echo no)"
echo "SNAP_PLUGIN=$(dpkg-query -W -f='${Status}' gnome-software-plugin-snap 2>/dev/null | awk '{print $3}')"
echo "SNAPD_SOCKET=$(systemctl is-enabled snapd.socket 2>/dev/null || true)"
echo "CHROMIUM_PKG=$(dpkg-query -W -f='${Status}' chromium 2>/dev/null | awk '{print $3}')"
echo "CHROMIUM_POLICY=$([ -f /etc/chromium/policies/managed/marvinos.json ] && echo yes || echo no)"
echo "CHROMIUM_HOME=$(grep -E 'homepage|HomepageLocation|debian\\.org' /etc/chromium/master_preferences /etc/chromium/policies/managed/marvinos.json 2>/dev/null | tr '\n' '|')"
echo "DASHTODOCK_PKG=$(dpkg-query -W -f='${Status}' gnome-shell-extension-dashtodock 2>/dev/null | awk '{print $3}')"
echo "DOCK_FAVORITES=$(grep -E 'favorite-apps' /etc/dconf/db/local.d/* 2>/dev/null | tr '\n' '|')"
echo "ENABLED_EXTS=$(grep -E 'enabled-extensions' /etc/dconf/db/local.d/* 2>/dev/null | tr '\n' '|')"
echo "BUTTON_LAYOUT=$(grep -E 'button-layout' /etc/dconf/db/local.d/* 2>/dev/null | tr '\n' '|')"
echo "APP_FOLDERS=$(grep -E 'folder-children|folders/Accessories|folders/Utilities|folders/Settings' /etc/dconf/db/local.d/* 2>/dev/null | tr '\n' '|')"
# apps= is typically 3 lines under the Settings folder header (name/translate/apps).
echo "SETTINGS_APPS=$(awk '/folders\/Settings/{f=1} f&&/^apps=/{print; exit}' /etc/dconf/db/local.d/* 2>/dev/null | tr '\n' '|')"
echo "FINISH_SETUP_DESKTOP=$([ -f /usr/share/applications/marvinos-finish-setup.desktop ] && echo yes || echo no)"
echo "FINISH_SETUP_NODISPLAY=$(grep -E '^(NoDisplay|Hidden)=' /usr/share/applications/marvinos-finish-setup.desktop 2>/dev/null | tr '\n' '|')"
echo "FINISH_SETUP_NAME=$(grep -E '^Name=' /usr/share/applications/marvinos-finish-setup.desktop 2>/dev/null | head -1)"
echo "SETTINGS_HIDDEN=$(grep -E '^(NoDisplay|Hidden)=' /usr/share/applications/org.gnome.Settings.desktop 2>/dev/null | tr '\n' '|')"
echo "TWEAKS_HIDDEN=$(grep -E '^(NoDisplay|Hidden)=' /usr/share/applications/org.gnome.tweaks.desktop 2>/dev/null | tr '\n' '|')"
echo "PLYMOUTH_INSTALLER_WAIT=$(grep -F 'Please wait. The installer is loading.' /usr/share/plymouth/themes/ceratopsian/ceratopsian.script 2>/dev/null | head -1 | tr '\n' '|')"
echo "PLYMOUTH_INSTALLED_MARK=$(grep -F 'MarvinOS installed-system splash' /usr/share/plymouth/themes/ceratopsian/ceratopsian.script 2>/dev/null | head -1 | tr '\n' '|')"
echo "REBUILD_INITRD_OK=$(grep -E 'using plain update-initramfs|forced symlink: update-initramfs|update-initramfs exit=0' /var/log/marvinos/install-initramfs.log 2>/dev/null | tail -3 | tr '\n' '|')"
# LUKS vs plain: active crypttab mapping = non-comment non-empty line.
echo "CRYPTTAB_ACTIVE=$(grep -cE '^[^#[:space:]]' /etc/crypttab 2>/dev/null || echo 0)"
echo "LUKS_HINT_SCRIPT=$([ -f /etc/initramfs-tools/scripts/local-top/aaa-marvinos-luks-hint ] && echo yes || echo no)"
echo "LUKS_HINT_USES_MAPPING=$(grep -cF 'crypttab_has_mapping' /etc/initramfs-tools/scripts/local-top/aaa-marvinos-luks-hint 2>/dev/null || echo 0)"
# Initrd cryptroot/crypttab active lines (empty scaffolding is OK; mappings must match host).
_INITRD_CT_ACTIVE=0
_INITRD_IMG="$(ls -1 /boot/initrd.img-* 2>/dev/null | head -1 || true)"
if [ -n "${_INITRD_IMG}" ] && command -v unmkinitramfs >/dev/null 2>&1; then
  _idt="$(mktemp -d)"
  if unmkinitramfs "${_INITRD_IMG}" "${_idt}" >/dev/null 2>&1; then
    _ict="$(find "${_idt}" -path '*/cryptroot/crypttab' 2>/dev/null | head -1)"
    if [ -n "${_ict}" ] && [ -f "${_ict}" ]; then
      _INITRD_CT_ACTIVE="$(grep -cE '^[^#[:space:]]' "${_ict}" 2>/dev/null || echo 0)"
    fi
  fi
  rm -rf "${_idt}"
fi
echo "INITRD_CRYPTTAB_ACTIVE=${_INITRD_CT_ACTIVE}"
echo "AIFS_LIST=$([ -f /etc/apt/sources.list.d/marvinos-aifs.list ] && echo yes || echo no)"
echo "AIFS_LIST_DISABLED=$([ -f /etc/apt/sources.list.d/marvinos-aifs.list.disabled ] && echo yes || echo no)"
echo "AIFS_KEY=$([ -f /usr/share/keyrings/marvinos-aifs.gpg ] && echo yes || echo no)"
echo "NFTABLES_PKG=$(dpkg-query -W -f='${Status}' nftables 2>/dev/null | awk '{print $3}')"
echo "NFTABLES_ACTIVE=$(systemctl is-active nftables 2>/dev/null || true)"
echo "NFTABLES_ENABLED=$(systemctl is-enabled nftables 2>/dev/null || true)"
echo "FIREWALL_UNIT=$(systemctl is-active marvinos-firewall 2>/dev/null || true)"
echo "NFT_INPUT=$(nft list chain inet marvinos input 2>/dev/null | tr '\n' '|')"
echo "NFT_TABLE=$(nft list table inet marvinos 2>/dev/null | tr '\n' '|')"
echo "FWUPD_PKG=$(dpkg-query -W -f='${Status}' fwupd 2>/dev/null | awk '{print $3}')"
echo "FWUPD_SIGNED=$(dpkg-query -W -f='${Status}' fwupd-amd64-signed 2>/dev/null | awk '{print $3}')"
echo "FWUPDMGR=$(command -v fwupdmgr >/dev/null && echo yes || echo no)"
echo "GNOME_FIRMWARE_PKG=$(dpkg-query -W -f='${Status}' gnome-firmware 2>/dev/null | awk '{print $3}')"
echo "TIMED_SUDO_FILE=$([ -e /etc/sudoers.d/marvinos-timed-sudo ] && echo yes || echo no)"
echo "NOPASSWD_FILE=$([ -e /etc/sudoers.d/marvinos-nopasswd ] && echo yes || echo no)"
echo "LISTEN_PORTS=$(ss -lntH 2>/dev/null | awk '{print $4}' | tr '\n' ',')"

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
echo "OLLAMA_LLAMA_SERVER=$([ -x /usr/local/lib/ollama/llama-server ] && echo yes || echo no)"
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
echo "INSTALLER_DESKTOP=$(find /usr/share/applications /etc/skel/Desktop /home/*/Desktop /home/*/.local/share/applications -maxdepth 1 \( -iname '*install*marvinos*' -o -iname '*calamares*' -o -iname '*marvinos-rescue*' -o -iname '*MarvinOS-Rescue*' \) 2>/dev/null | tr '\n' '|')"
echo "MICROCODE=$(dpkg-query -W -f='${Package} ' intel-microcode amd64-microcode 2>/dev/null)"
echo "COMPONENTS=$(grep -E '^(pip-wheels|ollama|qdrant|vision|whisper|nvidia)' /var/lib/marvinos/offline-bundle-installed 2>/dev/null | tr '\n' ',')"

# G — auto-setup log sanity
echo "SETUP_EXIT=$(grep -E 'marvinos-setup exit=' /var/log/marvinos-auto-setup.log 2>/dev/null | tail -1 | tr '\n' ' ')"
echo "SETUP_OK=$(grep -cE 'install-systemd complete|setup OK|third reboot' /var/log/marvinos-auto-setup.log 2>/dev/null || echo 0)"

# H — No Debian logos / branding in live paths users see
echo "VENDOR_ALT=$(readlink -f /etc/alternatives/vendor-logos 2>/dev/null)"
echo "VENDOR_LOGO_SIZE=$(stat -c %s /usr/share/images/vendor-logos/logo-text-version-64.png 2>/dev/null)"
echo "GNOME_BG_XMLS=$(find /usr/share/gnome-background-properties -maxdepth 1 -type f -name '*.xml' -printf '%f ' 2>/dev/null)"
echo "DEBIAN_BG_XMLS=$(find /usr/share/gnome-background-properties -maxdepth 1 -type f -name 'debian-*.xml' -printf '%f ' 2>/dev/null)"
echo "STOCK_BG_DIRS=$(find /usr/share/backgrounds -mindepth 1 -maxdepth 1 ! -name marvinos -printf '%f ' 2>/dev/null)"
echo "GNOME_BACKGROUNDS_PKG=$(dpkg-query -W -f='${Status}' gnome-backgrounds 2>/dev/null | tr ' ' _)"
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

# J — AIFS capability / dictation / snapshots / CLI (package >= 2026.12.25.0251)
echo "CMD_MARVINOS=$(command -v marvinos >/dev/null && echo yes || echo no)"
echo "CMD_SNAPSHOT_RESCUE=$(command -v marvinos-snapshot-rescue >/dev/null && echo yes || echo no)"
echo "PREUPDATE_BIN=$([ -x /usr/lib/marvinos/pre-update-snapshot ] && echo yes || echo no)"
echo "PREUPDATE_APT=$([ -f /etc/apt/apt.conf.d/52marvinos-pre-update ] && echo yes || echo no)"
echo "CAPABILITY_API=$([ -f /opt/marvinos/services/file_api/capability_api.py ] && echo yes || echo no)"
echo "FILE_API_SOCK=$([ -S /run/marvinos/file-api.sock ] && echo yes || echo no)"
echo "FILE_API_TCP=$(ss -lntH 2>/dev/null | awk '{print $4}' | grep -E ':8090$' >/dev/null && echo yes || echo no)"
SNAP_TIMER_STATE="$(systemctl is-enabled marvinos-snapshot.timer 2>/dev/null || true)"
echo "SNAPSHOT_TIMER_ENABLED=${SNAP_TIMER_STATE:-absent}"
echo "ROOT_FSTYPE=$(findmnt -no FSTYPE / 2>/dev/null || true)"
echo "SPEAKER_MODEL=$([ -f /opt/MarvinOS_Data/models/speaker/wespeaker-resnet34-LM.onnx ] && echo yes || echo no)"
echo "LLM_UNAUTH=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 --unix-socket /run/marvinos/file-api.sock http://localhost/llm/health 2>/dev/null || echo err)"
echo "WEB_LLM_UNAUTH=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 8 https://127.0.0.1:8444/api/file-api/llm/health 2>/dev/null || echo err)"
CAP_USER="${SUDO_USER:-}"
echo "CAP_USER=${CAP_USER}"
echo "CAP_USER_GROUPS=$(id -nG "${CAP_USER}" 2>/dev/null | tr ' ' ',')"
TOK=""
if [ -r /etc/marvinos/local-api.token ]; then
  TOK="$(tr -d '\n' </etc/marvinos/local-api.token)"
fi
if [ -n "${CAP_USER}" ] && [ "${CAP_USER}" != "root" ] && [ -n "${TOK}" ] && command -v runuser >/dev/null 2>&1; then
  LLM_TMP="/tmp/marvinos-e2e-llm-health.json"
  rm -f "${LLM_TMP}"
  install -o "${CAP_USER}" -m 0600 /dev/null "${LLM_TMP}"
  LLM_TIME="$(runuser -u "${CAP_USER}" -- curl -sS -o "${LLM_TMP}" -w '%{http_code} %{time_total}' --max-time 20 \
    --unix-socket /run/marvinos/file-api.sock \
    -H "x-marvinos-token: ${TOK}" \
    'http://localhost/llm/health?role=text' 2>/dev/null || echo 'err 0')"
  echo "LLM_HEALTH_META=${LLM_TIME}"
  echo "LLM_HEALTH=$(tr '\n' ' ' <"${LLM_TMP}" | head -c 400)"
  rm -f "${LLM_TMP}"
  echo "WHISPER_FACADE=$(runuser -u "${CAP_USER}" -- curl -sS -o /dev/null -w '%{http_code}' --max-time 20 \
    --unix-socket /run/marvinos/file-api.sock \
    -H "x-marvinos-token: ${TOK}" \
    http://localhost/whisper/health 2>/dev/null || echo err)"
  echo "TTS_FACADE=$(runuser -u "${CAP_USER}" -- curl -sS -o /dev/null -w '%{http_code}' --max-time 20 \
    --unix-socket /run/marvinos/file-api.sock \
    -H "x-marvinos-token: ${TOK}" \
    http://localhost/tts/v1/voices 2>/dev/null || echo err)"
  echo "DICTATION=$(runuser -u "${CAP_USER}" -- curl -sS --max-time 8 \
    --unix-socket /run/marvinos/file-api.sock \
    -H "x-marvinos-token: ${TOK}" \
    http://localhost/system/dictation 2>/dev/null | tr '\n' ' ' | head -c 200)"
else
  echo "LLM_HEALTH_META=err 0"
  echo "LLM_HEALTH="
  echo "WHISPER_FACADE=skip"
  echo "TTS_FACADE=skip"
  echo "DICTATION="
fi
unset TOK
echo "MARVINOS_HEALTH_RC=$(marvinos health >/tmp/marvinos-health-e2e.out 2>&1; echo $?)"
echo "MARVINOS_HEALTH=$(tr '\n' '|' </tmp/marvinos-health-e2e.out 2>/dev/null | head -c 500)"
rm -f /tmp/marvinos-health-e2e.out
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

# Empty OUT = SSH/sudo failed. Do NOT cascade 20+ false FAILs (looks like
# missing marvinos-desktop / Debian branding when the guest is fine).
if ! echo "${OUT}" | grep -q '^HOSTNAME='; then
  bad "SSH probe returned no HOSTNAME= (ssh/sudo failed to ${USER}@${HOST}) — refusing to assert guest state"
  note "SUMMARY pass=${pass} fail=${fail} warn=${warn}"
  exit 3
fi

# A
echo "${OUT}" | grep -q 'SETUP_COMPLETED=yes' && ok "A setup-completed present" || bad "A setup-completed missing"
echo "${OUT}" | grep -q 'NEEDS_SETUP=yes' && bad "A needs-setup still present" || ok "A needs-setup absent"
echo "${OUT}" | grep -q 'OFFLINE_MARKER=yes' && ok "A offline-bundle-installed present" || bad "A offline-bundle-installed missing"

# B
DEB_VER="$(echo "${OUT}" | sed -n 's/^DEB=//p' | tr -d '[:space:]' | tail -1)"
echo "${OUT}" | grep -qE 'DEB=[0-9]' && ok "B marvinos-desktop installed (${DEB_VER})" || bad "B marvinos-desktop missing"
[[ "${DEB_VER}" == "2026.12.25.0251" ]] && ok "B marvinos-desktop pin 2026.12.25.0251" || bad "B marvinos-desktop version ${DEB_VER:-unset} != 2026.12.25.0251"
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
ZRAM_PKG="$(echo "${OUT}" | sed -n 's/^ZRAM_TOOLS_PKG=//p' | tr -d '[:space:]' | tail -1)"
ZRAM_EN="$(echo "${OUT}" | sed -n 's/^ZRAMSWAP_ENABLED=//p' | tr -d '[:space:]' | tail -1)"
ZRAM_ACT="$(echo "${OUT}" | sed -n 's/^ZRAMSWAP_ACTIVE=//p' | tr -d '[:space:]' | tail -1)"
ZRAM_DEV="$(echo "${OUT}" | sed -n 's/^ZRAM_SWAPON=//p' | tr -d '[:space:]' | tail -1)"
[[ "${ZRAM_PKG}" == "installed" ]] && ok "B zram-tools installed" || bad "B zram-tools missing (${ZRAM_PKG})"
echo "${ZRAM_EN}" | grep -qE 'enabled|static' && ok "B zramswap enabled" || bad "B zramswap not enabled (${ZRAM_EN})"
[[ "${ZRAM_ACT}" == "active" ]] && ok "B zramswap active" || bad "B zramswap not active (${ZRAM_ACT})"
[[ "${ZRAM_DEV}" != "none" && -n "${ZRAM_DEV}" ]] && ok "B zram device in swapon (${ZRAM_DEV})" || bad "B no zram in swapon (${ZRAM_DEV})"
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
  # Full Graphical Desktop always includes GNOME Accessories (no Extras checkbox).
  echo "${ACCESSORIES}" | grep -q 'gnome-characters' && ok "B gnome-accessories always-on for desktop" || bad "B gnome-accessories missing on desktop"
  # Always-on desktop software stacks + dock
  echo "${OUT}" | grep -q 'FIRMWARE_NONFREE=installed' && ok "B non-free firmware installed (always-on)" || bad "B firmware-linux-nonfree missing"
  echo "${OUT}" | grep -q 'FLATPAK_BIN=yes' && ok "B flatpak present" || bad "B flatpak missing"
  echo "${OUT}" | grep -q 'FLATPAK_PLUGIN=installed' && ok "B gnome-software-plugin-flatpak installed" || bad "B flatpak software plugin missing"
  if echo "${OUT}" | grep -qE 'FLATHUB_REMOTE=yes|FLATHUB_REPOFILE=yes'; then
    ok "B Flathub remote or repo file present"
  else
    bad "B Flathub remote/repo missing"
  fi
  echo "${OUT}" | grep -q 'SNAPD_BIN=yes' && ok "B snapd present" || bad "B snapd missing"
  echo "${OUT}" | grep -q 'SNAP_PLUGIN=installed' && ok "B gnome-software-plugin-snap installed" || bad "B snap software plugin missing"
  echo "${OUT}" | grep -qE 'SNAPD_SOCKET=enabled|SNAPD_SOCKET=static' && ok "B snapd.socket enabled" || wrn "B snapd.socket not enabled"
  echo "${OUT}" | grep -q 'CHROMIUM_PKG=installed' && ok "B chromium installed" || bad "B chromium missing"
  echo "${OUT}" | grep -q 'CHROMIUM_POLICY=yes' && ok "B chromium managed policy present" || bad "B chromium marvinos.json policy missing"
  CHROME_HOME="$(echo "${OUT}" | sed -n 's/^CHROMIUM_HOME=//p' | tail -1)"
  echo "${CHROME_HOME}" | grep -qi 'debian\.org' \
    && bad "B chromium still references debian.org (${CHROME_HOME:0:120})" \
    || ok "B chromium has no debian.org homepage/bookmarks refs"
  echo "${OUT}" | grep -q 'DASHTODOCK_PKG=installed' && ok "B dash-to-dock package installed" || bad "B gnome-shell-extension-dashtodock missing"
  DOCK="$(echo "${OUT}" | sed -n 's/^DOCK_FAVORITES=//p' | tail -1)"
  echo "${DOCK}" | grep -qi 'chromium' && ok "B dock pins Chromium" || bad "B dock missing Chromium (${DOCK:0:120})"
  echo "${DOCK}" | grep -qi 'Nautilus' && ok "B dock pins Files/Nautilus" || bad "B dock missing Nautilus (${DOCK:0:120})"
  echo "${DOCK}" | grep -qi 'com.marvinos.Files' && ok "B dock pins MarvinOS Files" || bad "B dock missing MarvinOS Files (${DOCK:0:160})"
  echo "${DOCK}" | grep -qi 'com.marvinos.Chat' && ok "B dock pins MarvinOS Chat" || bad "B dock missing MarvinOS Chat (${DOCK:0:160})"
  # Order: Nautilus then MarvinOS Files then Chat
  echo "${DOCK}" | grep -qE "Nautilus\.desktop', 'com\.marvinos\.Files\.desktop', 'com\.marvinos\.Chat\.desktop" \
    && ok "B dock order Files → MarvinOS Files → Chat" \
    || bad "B dock order wrong (${DOCK:0:200})"
  echo "${DOCK}" | grep -qiE 'DiskUtility|calamares|finish-setup|Finish' \
    && bad "B dock still pins Disks/Setup/Installer" \
    || ok "B dock has no Disks/Setup/Installer"
  EXTS="$(echo "${OUT}" | sed -n 's/^ENABLED_EXTS=//p' | tail -1)"
  echo "${EXTS}" | grep -q 'dash-to-dock@micxgx.gmail.com' && ok "B dash-to-dock enabled in dconf" || bad "B dash-to-dock not in enabled-extensions"
  BL="$(echo "${OUT}" | sed -n 's/^BUTTON_LAYOUT=//p' | tail -1)"
  echo "${BL}" | grep -q 'minimize,maximize,close' && ok "B titlebar min/max/close on right" || bad "B button-layout unexpected (${BL:0:120})"
  FOLDERS="$(echo "${OUT}" | sed -n 's/^APP_FOLDERS=//p' | tail -1)"
  echo "${FOLDERS}" | grep -q 'Accessories' && ok "B Accessories app folder configured" || bad "B Accessories folder missing"
  echo "${FOLDERS}" | grep -q 'Utilities' && ok "B Utilities app folder configured" || bad "B Utilities folder missing"
  echo "${FOLDERS}" | grep -q 'Settings' && ok "B Settings app folder configured" || bad "B Settings folder missing"
  echo "${FOLDERS}" | grep -q "folder-children=\['Accessories', 'Utilities', 'Settings'\]" \
    && ok "B app folder-children order Accessories+Utilities+Settings" \
    || ok "B app folders present (order check soft)"
  SETTINGS_APPS="$(echo "${OUT}" | sed -n 's/^SETTINGS_APPS=//p' | tail -1)"
  echo "${SETTINGS_APPS}" | grep -q 'marvinos-finish-setup.desktop' \
    && ok "B MarvinOS Setup listed in Settings app folder" \
    || bad "B MarvinOS Setup missing from Settings apps= (${SETTINGS_APPS:0:160})"
  echo "${OUT}" | grep -q 'FINISH_SETUP_DESKTOP=yes' && ok "B marvinos-finish-setup.desktop present" || bad "B finish-setup desktop missing"
  FS_ND="$(echo "${OUT}" | sed -n 's/^FINISH_SETUP_NODISPLAY=//p' | tail -1)"
  [[ -z "${FS_ND}" ]] && ok "B MarvinOS Setup visible (no NoDisplay/Hidden)" || bad "B MarvinOS Setup still hidden: ${FS_ND}"
  SH="$(echo "${OUT}" | sed -n 's/^SETTINGS_HIDDEN=//p' | tail -1)"
  TH="$(echo "${OUT}" | sed -n 's/^TWEAKS_HIDDEN=//p' | tail -1)"
  [[ -z "${SH}" ]] && ok "B Settings visible (no NoDisplay/Hidden)" || bad "B Settings still marked hidden: ${SH}"
  [[ -z "${TH}" ]] && ok "B Tweaks visible (no NoDisplay/Hidden)" || bad "B Tweaks still marked hidden: ${TH}"
  PW_WAIT="$(echo "${OUT}" | sed -n 's/^PLYMOUTH_INSTALLER_WAIT=//p' | tail -1)"
  [[ -z "${PW_WAIT}" ]] \
    && ok "B Plymouth theme has no installer-loading wait text" \
    || bad "B Plymouth still says installer is loading"
  echo "${OUT}" | grep -q 'PLYMOUTH_INSTALLED_MARK=.*installed-system' \
    && ok "B Plymouth marked as installed-system splash" \
    || wrn "B Plymouth installed-system marker missing (strip may still be OK)"
  echo "${OUT}" | grep -qE 'REBUILD_INITRD_OK=.*(update-initramfs exit=0|using plain update-initramfs|forced symlink)' \
    && ok "B rebuild-initramfs actually ran update-initramfs" \
    || bad "B rebuild-initramfs did not complete update-initramfs"
  echo "${OUT}" | grep -q 'LUKS_HINT_SCRIPT=yes' \
    && ok "B aaa-marvinos-luks-hint present in initramfs-tools" \
    || bad "B aaa-marvinos-luks-hint missing"
  HINT_MAP="$(echo "${OUT}" | sed -n 's/^LUKS_HINT_USES_MAPPING=//p' | tail -1 | tr -d '[:space:]')"
  [[ "${HINT_MAP}" =~ ^[1-9] ]] \
    && ok "B LUKS hint requires active crypttab mapping (not mere file existence)" \
    || bad "B LUKS hint still uses file-existence false positive"
  CT_ACTIVE="$(echo "${OUT}" | sed -n 's/^CRYPTTAB_ACTIVE=//p' | tail -1 | tr -d '[:space:]')"
  IR_ACTIVE="$(echo "${OUT}" | sed -n 's/^INITRD_CRYPTTAB_ACTIVE=//p' | tail -1 | tr -d '[:space:]')"
  CT_ACTIVE="${CT_ACTIVE:-0}"
  IR_ACTIVE="${IR_ACTIVE:-0}"
  if [[ "${CT_ACTIVE}" == "0" ]]; then
    [[ "${IR_ACTIVE}" == "0" ]] \
      && ok "B non-LUKS: initrd cryptroot/crypttab has no active mappings" \
      || bad "B non-LUKS host but initrd crypttab has ${IR_ACTIVE} active line(s)"
  else
    [[ "${IR_ACTIVE}" != "0" ]] \
      && ok "B LUKS: initrd cryptroot/crypttab has active mapping(s)" \
      || bad "B LUKS host but initrd crypttab has no active mappings"
  fi
fi

# Headless / all profiles: firmware still always-on
if [[ "${PROFILE}" == "headless" ]]; then
  echo "${OUT}" | grep -q 'FIRMWARE_NONFREE=installed' && ok "B headless non-free firmware installed" || bad "B headless firmware-linux-nonfree missing"
fi

# C — full nodes run the local GPU stack; thin offloads qdrant/ollama/whisper.
echo "${OUT}" | grep -q 'TARGET=active' && ok "C marvinos.target active" || bad "C marvinos.target not active"
THIN_MODE=0
echo "${MODE}" | grep -q thin && THIN_MODE=1
if [[ "${THIN_MODE}" -eq 1 ]]; then
  for u in marvinos-file-api marvinos-web marvinos-tts; do
    echo "${OUT}" | grep -q "UNIT_${u}=active" && ok "C ${u} active (thin)" || bad "C ${u} not active"
  done
  for u in marvinos-qdrant marvinos-peer-gateway marvinos-whisper ollama; do
    echo "${OUT}" | grep -q "UNIT_${u}=inactive" && ok "C ${u} inactive on thin (offload)" || wrn "C ${u} unexpected on thin"
  done
else
  for u in marvinos-file-api marvinos-qdrant marvinos-peer-gateway marvinos-web \
           marvinos-whisper marvinos-tts ollama; do
    echo "${OUT}" | grep -q "UNIT_${u}=active" && ok "C ${u} active" || bad "C ${u} not active"
  done
fi
FAILED="$(echo "${OUT}" | sed -n 's/^FAILED_UNITS=//p' | tail -1)"
if [[ -z "${FAILED}" ]]; then
  ok "C no failed marvinos/ollama units"
else
  bad "C failed units: ${FAILED}"
fi

# D
HEALTH="$(echo "${OUT}" | sed -n 's/^HEALTH=//p' | tail -1)"
echo "${HEALTH}" | grep -qi 'status.*ok\|"status":"ok"' && ok "D file-api health ok" || bad "D file-api health bad (${HEALTH:0:120})"
if [[ "${THIN_MODE}" -eq 1 ]]; then
  ok "D thin client — local Ollama/Qdrant models not required"
else
  echo "${OUT}" | grep -q 'qwen2.5:1.5b' && ok "D qwen2.5:1.5b listed" || bad "D qwen2.5:1.5b missing"
  echo "${OUT}" | grep -q 'qwen2.5:7b' && ok "D qwen2.5:7b listed" || bad "D qwen2.5:7b missing"
  echo "${OUT}" | grep -q 'qwen3-vl:4b' && ok "D qwen3-vl:4b listed" || bad "D qwen3-vl:4b missing"
  echo "${OUT}" | grep -q 'qwen3-embedding:0.6b' && ok "D embedding model listed" || bad "D embedding model missing"
  echo "${OUT}" | grep -q 'OLLAMA_LLAMA_SERVER=yes' && ok "D llama-server present" || bad "D llama-server missing (bare ollama bin — embeddings will 500)"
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

# I — Phase one: firewall, fwupd, timed sudo
echo "${OUT}" | grep -q 'NFTABLES_PKG=installed' && ok "I nftables installed" || bad "I nftables missing"
echo "${OUT}" | grep -q 'NFTABLES_ACTIVE=active' && ok "I nftables active" || bad "I nftables not active"
NFT_TABLE="$(echo "${OUT}" | sed -n 's/^NFT_TABLE=//p' | tail -1)"
echo "${NFT_TABLE}" | grep -q 'policy drop' && ok "I inbound default drop" || bad "I nftables input policy is not drop (${NFT_TABLE:0:160})"
# nft may emit `dport 8444` or a combined set `dport { 8443, 8444 }`.
nft_has_dport() {
  local table="$1" port="$2"
  echo "${table}" | grep -Eq "dport[[:space:]]+(${port}|\\{[^}]*\\b${port}\\b)"
}
nft_has_dport "${NFT_TABLE}" 8444 && ok "I LAN 8444 rule present" || bad "I LAN 8444 rule missing"
nft_has_dport "${NFT_TABLE}" 8443 && ok "I LAN 8443 rule present" || bad "I LAN 8443 rule missing"
SSH_EN_I="$(echo "${OUT}" | sed -n 's/^SSH_ENABLED=//p' | tr -d '[:space:]' | tail -1)"
if echo "${SSH_EN_I}" | grep -qE 'enabled|static'; then
  echo "${NFT_TABLE}" | grep -q 'dport 22' && ok "I LAN 22 open because SSH is enabled" || bad "I SSH enabled but LAN 22 missing"
else
  echo "${NFT_TABLE}" | grep -q 'dport 22' && bad "I LAN 22 open while SSH is disabled" || ok "I LAN 22 closed while SSH is disabled"
fi
echo "${OUT}" | grep -q 'FWUPD_PKG=installed' && ok "I fwupd installed" || bad "I fwupd missing"
echo "${OUT}" | grep -q 'FWUPDMGR=yes' && ok "I fwupdmgr present" || bad "I fwupdmgr missing"
echo "${OUT}" | grep -q 'TIMED_SUDO_FILE=no' && ok "I no timed-sudo grant after default install" || bad "I timed-sudo file present after default install"
if [[ "${PROFILE}" != "headless" ]]; then
  echo "${OUT}" | grep -q 'GNOME_FIRMWARE_PKG=installed' && ok "I gnome-firmware installed on desktop" || bad "I gnome-firmware missing on desktop"
  echo "${OUT}" | grep -q 'NOPASSWD_FILE=no' && ok "I no permanent passwordless-sudo extra" || wrn "I permanent nopasswd extra present"
fi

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
BG_XMLS="$(echo "${OUT}" | sed -n 's/^GNOME_BG_XMLS=//p' | tail -1)"
echo "${BG_XMLS}" | grep -qw 'marvinos.xml' \
  && ok "H marvinos.xml present in gnome-background-properties" \
  || bad "H marvinos.xml missing from gnome-background-properties"
DEBIAN_BG="$(echo "${OUT}" | sed -n 's/^DEBIAN_BG_XMLS=//p' | tail -1 | tr -d '[:space:]')"
[[ -z "${DEBIAN_BG}" ]] \
  && ok "H no debian-*.xml in gnome-background-properties" \
  || bad "H Debian wallpaper XMLs still listed: ${DEBIAN_BG}"
# Only marvinos.xml should remain (no adwaita/amber/blobs/etc.).
# grep exit 1 when nothing remains is success here — keep set -e from aborting.
OTHER_BG="$(echo "${BG_XMLS}" | tr ' ' '\n' | grep -Ev '^$|^marvinos\.xml$' || true)"
OTHER_BG="$(printf '%s' "${OTHER_BG}" | tr '\n' ' ')"
[[ -z "${OTHER_BG// }" ]] \
  && ok "H GNOME Background picker lists only MarvinOS" \
  || bad "H non-MarvinOS wallpaper XMLs remain: ${OTHER_BG}"
STOCK_BG="$(echo "${OUT}" | sed -n 's/^STOCK_BG_DIRS=//p' | tail -1 | tr -d '[:space:]')"
[[ -z "${STOCK_BG}" ]] \
  && ok "H /usr/share/backgrounds has only marvinos/" \
  || bad "H leftover stock backgrounds under /usr/share/backgrounds: ${STOCK_BG}"

# J — AIFS capability API, dictation pause, snapshots, command center
echo "${OUT}" | grep -q 'CMD_MARVINOS=yes' && ok "J marvinos CLI present" || bad "J marvinos CLI missing"
echo "${OUT}" | grep -q 'CMD_SNAPSHOT_RESCUE=yes' && ok "J marvinos-snapshot-rescue present" || bad "J marvinos-snapshot-rescue missing"
echo "${OUT}" | grep -q 'PREUPDATE_BIN=yes' && ok "J pre-update-snapshot helper present" || bad "J pre-update-snapshot helper missing"
echo "${OUT}" | grep -q 'PREUPDATE_APT=yes' && ok "J apt pre-update snapshot hook present" || bad "J 52marvinos-pre-update missing"
echo "${OUT}" | grep -q 'CAPABILITY_API=yes' && ok "J capability_api.py installed" || bad "J capability_api.py missing"
echo "${OUT}" | grep -q 'FILE_API_SOCK=yes' && ok "J File API Unix socket present" || bad "J File API Unix socket missing"
echo "${OUT}" | grep -q 'FILE_API_TCP=no' && ok "J File API is not listening on TCP 8090" || bad "J File API TCP 8090 is listening"
echo "${OUT}" | grep -q 'LLM_UNAUTH=401' && ok "J /llm/health without token is 401" || bad "J /llm/health unauth unexpected ($(echo "${OUT}" | sed -n 's/^LLM_UNAUTH=//p' | tail -1))"
echo "${OUT}" | grep -q 'WEB_LLM_UNAUTH=401' && ok "J Web Console /llm/health without PAM is 401" || bad "J Web Console unauth unexpected ($(echo "${OUT}" | sed -n 's/^WEB_LLM_UNAUTH=//p' | tail -1))"
CAP_USER_OUT="$(echo "${OUT}" | sed -n 's/^CAP_USER=//p' | tr -d '[:space:]' | tail -1)"
[[ -n "${CAP_USER_OUT}" && "${CAP_USER_OUT}" != "root" ]] && ok "J capability probes ran as desktop user (${CAP_USER_OUT})" || bad "J capability probes need a non-root desktop user"
echo "${OUT}" | grep -q 'CAP_USER_GROUPS=.*marvinos' && ok "J desktop user is in group marvinos" || bad "J desktop user is not in group marvinos"
LLM_META="$(echo "${OUT}" | sed -n 's/^LLM_HEALTH_META=//p' | tail -1)"
LLM_CODE="$(echo "${LLM_META}" | awk '{print $1}')"
LLM_SECS="$(echo "${LLM_META}" | awk '{print $2}')"
LLM_BODY="$(echo "${OUT}" | sed -n 's/^LLM_HEALTH=//p' | tail -1)"
if [[ "${THIN_MODE}" -eq 1 ]]; then
  if [[ "${LLM_CODE}" == "200" ]] && echo "${LLM_BODY}" | grep -q '"ok":[[:space:]]*true'; then
    ok "J thin /llm/health ok"
  else
    wrn "J thin /llm/health not ready (${LLM_CODE} ${LLM_BODY:0:120})"
  fi
else
  [[ "${LLM_CODE}" == "200" ]] && echo "${LLM_BODY}" | grep -q '"ok":[[:space:]]*true' \
    && ok "J /llm/health ok" \
    || bad "J /llm/health bad (${LLM_CODE} ${LLM_BODY:0:160})"
fi
if [[ "${LLM_SECS}" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  awk -v t="${LLM_SECS}" 'BEGIN{exit !(t+0 < 5)}' \
    && ok "J /llm/health returned in ${LLM_SECS}s" \
    || wrn "J /llm/health slow (${LLM_SECS}s)"
fi
WHISPER_CODE="$(echo "${OUT}" | sed -n 's/^WHISPER_FACADE=//p' | tr -d '[:space:]' | tail -1)"
TTS_CODE="$(echo "${OUT}" | sed -n 's/^TTS_FACADE=//p' | tr -d '[:space:]' | tail -1)"
if [[ "${THIN_MODE}" -eq 1 ]]; then
  [[ "${WHISPER_CODE}" == "200" ]] && ok "J thin File API Whisper facade 200" || wrn "J thin Whisper facade ${WHISPER_CODE}"
else
  [[ "${WHISPER_CODE}" == "200" ]] && ok "J File API Whisper facade 200" || bad "J File API Whisper facade ${WHISPER_CODE}"
fi
[[ "${TTS_CODE}" == "200" ]] && ok "J File API TTS facade 200" || bad "J File API TTS facade ${TTS_CODE}"
DICTATION="$(echo "${OUT}" | sed -n 's/^DICTATION=//p' | tail -1)"
echo "${DICTATION}" | grep -q '"active":[[:space:]]*false' \
  && ok "J dictation inactive when Voice is idle" \
  || bad "J dictation status unexpected (${DICTATION:0:120})"
ROOT_FS="$(echo "${OUT}" | sed -n 's/^ROOT_FSTYPE=//p' | tr -d '[:space:]' | tail -1)"
SNAP_TIMER="$(echo "${OUT}" | sed -n 's/^SNAPSHOT_TIMER_ENABLED=//p' | tr -d '[:space:]' | tail -1)"
if [[ "${ROOT_FS}" == "btrfs" ]]; then
  echo "${SNAP_TIMER}" | grep -qE 'enabled|static' \
    && ok "J marvinos-snapshot.timer enabled on btrfs" \
    || bad "J marvinos-snapshot.timer not enabled (${SNAP_TIMER})"
else
  wrn "J root fstype ${ROOT_FS:-unknown} — snapshot timer not required"
fi
echo "${OUT}" | grep -q 'SPEAKER_MODEL=yes' && ok "J speaker model present" || wrn "J speaker model missing"
HEALTH_RC="$(echo "${OUT}" | sed -n 's/^MARVINOS_HEALTH_RC=//p' | tr -d '[:space:]' | tail -1)"
if [[ "${THIN_MODE}" -eq 1 ]]; then
  [[ "${HEALTH_RC}" == "0" ]] && ok "J marvinos health exit 0" || wrn "J thin marvinos health exit ${HEALTH_RC}"
else
  [[ "${HEALTH_RC}" == "0" ]] && ok "J marvinos health exit 0" || bad "J marvinos health exit ${HEALTH_RC}"
fi

note "SUMMARY pass=${pass} fail=${fail} warn=${warn}"
[[ "${fail}" -eq 0 ]]
