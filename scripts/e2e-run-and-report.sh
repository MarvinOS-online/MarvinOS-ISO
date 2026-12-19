#!/usr/bin/env bash
# Headless MarvinOS VM100 e2e: boot ISO → Calamares → three-reboot → verify logs.
# Designed to run unattended; prints a final report. Agent only needed on failure.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROXMOX="${E2E_PROXMOX:-root@10.9.0.54}"
VMID="${E2E_VMID:-100}"
ISO_NAME="${E2E_ISO_NAME:-MarvinOS-latest.iso}"
# desktop (default) or headless — drives Extras checkboxes + postinstall ready OCR
E2E_PROFILE="${E2E_PROFILE:-desktop}"
# 1 = uncheck Encrypt on Partitions; postinstall fails if unlock splash appears
E2E_NO_LUKS="${E2E_NO_LUKS:-0}"
# DHCP can move (.150 → .153 observed); override with E2E_GUEST_HOST or discover.
GUEST_HOST="${E2E_GUEST_HOST:-10.9.0.153}"
STAMP="$(date +%Y%m%d-%H%M%S)-vm${VMID}"
OUT_DIR="${ROOT}/out"
REPORT="${OUT_DIR}/e2e-report-${E2E_PROFILE}-${STAMP}.txt"
LOG="${OUT_DIR}/e2e-run-${E2E_PROFILE}-${STAMP}.log"
REMOTE_SHOT_DIR="/tmp/e2e_shots_${E2E_PROFILE}_${STAMP}"
LOCAL_SHOT_DIR="${OUT_DIR}/screenshots/${E2E_PROFILE}-${STAMP}"
mkdir -p "${OUT_DIR}" "${LOCAL_SHOT_DIR}"

RIGHTS=()
WRONGS=()
PHASE="init"

right() { RIGHTS+=("$*"); echo "RIGHT: $*" | tee -a "${REPORT}" "${LOG}"; }
wrong() { WRONGS+=("$*"); echo "WRONG: $*" | tee -a "${REPORT}" "${LOG}"; }
phase() { PHASE="$1"; echo "=== PHASE ${PHASE} $(date -Is) ===" | tee -a "${REPORT}" "${LOG}"; }
ssh_px() { ssh -o BatchMode=yes -o ConnectTimeout=20 "${PROXMOX}" "$@"; }
scp_px() { scp -o BatchMode=yes "$@"; }

: >"${REPORT}"
{
  echo "MarvinOS e2e run-and-report"
  echo "stamp=${STAMP}"
  echo "vmid=${VMID}"
  echo "iso=${ISO_NAME}"
  echo "profile=${E2E_PROFILE}"
  echo "no_luks=${E2E_NO_LUKS}"
  echo "started=$(date -Is)"
} | tee -a "${REPORT}" "${LOG}"

# Per-VM script dir so parallel e2e on two VMIDs do not kill each other.
E2E_REMOTE_DIR="/tmp/e2e-vm${VMID}"

cleanup_remote() {
  # Only kill python jobs for this VMID's script dir (parallel-safe).
  # Use [p]ython3 so pkill does not match its own argv (ssh exit 255).
  ssh_px "pkill -f '[p]ython3 ${E2E_REMOTE_DIR}/' 2>/dev/null || true" || true
}

die() {
  wrong "$*"
  echo "FAILED_PHASE=${PHASE}" | tee -a "${REPORT}" "${LOG}"
  finish 1
}

finish() {
  local ec="$1"
  # Always collect phase screenshots (even on failure) for review
  scp_px -r "${PROXMOX}:${REMOTE_SHOT_DIR}/." "${LOCAL_SHOT_DIR}/" >/dev/null 2>&1 || true
  ln -sfn "${LOCAL_SHOT_DIR}" "${OUT_DIR}/screenshots/${E2E_PROFILE}-latest" 2>/dev/null || true
  local nshots
  nshots="$(find "${LOCAL_SHOT_DIR}" -maxdepth 1 -name '*.png' 2>/dev/null | wc -l | tr -d '[:space:]')"
  {
    echo
    echo "===== SCREENSHOTS (${nshots}) ====="
    echo "dir=${LOCAL_SHOT_DIR}"
    ls -1 "${LOCAL_SHOT_DIR}"/*.png 2>/dev/null || echo "(none)"
    echo
    echo "===== WENT RIGHT (${#RIGHTS[@]}) ====="
    if [[ ${#RIGHTS[@]} -eq 0 ]]; then echo "(none)"; else printf ' - %s\n' "${RIGHTS[@]}"; fi
    echo
    echo "===== WENT WRONG (${#WRONGS[@]}) ====="
    if [[ ${#WRONGS[@]} -eq 0 ]]; then echo "(none)"; else printf ' - %s\n' "${WRONGS[@]}"; fi
    echo
    echo "ended=$(date -Is) exit=${ec} report=${REPORT}"
  } | tee -a "${REPORT}" "${LOG}"
  # Keep ISO attached until verified; detach on success
  if [[ "${ec}" -eq 0 ]]; then
    ssh_px "qm set ${VMID} -ide2 none,media=cdrom" >/dev/null 2>&1 || true
  fi
  exit "${ec}"
}

trap 'cleanup_remote' EXIT

phase "prepare"
cleanup_remote
if [[ "${VMID}" == "100" ]]; then
  ssh_px "marvinos-host-release-vm100-disk || true"
fi
ssh_px "qm set ${VMID} -ide2 local:iso/${ISO_NAME},media=cdrom"
# Boot script needs QMP — start VM if stopped (do not change hardware).
ssh_px "qm status ${VMID} | grep -q running || qm start ${VMID}"
ssh_px "qm config ${VMID} | egrep 'ide2|boot:|cores:|memory:|scsi0:|hostpci|name:'" | tee -a "${LOG}"
right "ISO ${ISO_NAME} attached on ide2 (VM ${VMID})"

# Offline e2e: drop guest *egress* after Calamares (during live install NM dialogs
# spam if blocked early). Host→guest SSH still works. Unblocked before verify.
# Toggle with E2E_BLOCK_GUEST_NET=0 to leave network up.
GUEST_MAC="$(ssh_px "qm config ${VMID}" | sed -n 's/^net0:.*virtio=\([^,]*\).*/\1/p' | head -1 || true)"
restore_guest_net() {
  [[ -n "${GUEST_MAC}" ]] || return 0
  ssh_px "iptables -D FORWARD -m mac --mac-source ${GUEST_MAC} -j DROP 2>/dev/null || true
    ebtables -D FORWARD -s ${GUEST_MAC} -j DROP 2>/dev/null || true
    true" || true
}
block_guest_net() {
  [[ "${E2E_BLOCK_GUEST_NET:-1}" == "1" ]] || return 0
  [[ -n "${GUEST_MAC}" ]] || return 0
  ssh_px "iptables -C FORWARD -m mac --mac-source ${GUEST_MAC} -j DROP 2>/dev/null || iptables -I FORWARD -m mac --mac-source ${GUEST_MAC} -j DROP
    command -v ebtables >/dev/null && { ebtables -C FORWARD -s ${GUEST_MAC} -j DROP 2>/dev/null || ebtables -I FORWARD -s ${GUEST_MAC} -j DROP; }
    true" || true
}
trap 'cleanup_remote; restore_guest_net' EXIT

phase "sync-scripts"
ssh_px "mkdir -p '${E2E_REMOTE_DIR}'"
scp_px \
  "${ROOT}/scripts/e2e_qmp_poller.py" \
  "${ROOT}/scripts/e2e-reinstall-boot-dvd.py" \
  "${ROOT}/scripts/e2e-ensure-english.py" \
  "${ROOT}/scripts/e2e-calamares-full.py" \
  "${ROOT}/scripts/e2e-kick-reboot.py" \
  "${ROOT}/scripts/e2e-postinstall-luks-watch.py" \
  "${PROXMOX}:${E2E_REMOTE_DIR}/"
right "e2e scripts synced to Proxmox ${E2E_REMOTE_DIR}"

boot_and_english() {
  local attempt="$1"
  phase "boot-dvd-attempt-${attempt}"
  ssh_px "rm -rf '${REMOTE_SHOT_DIR}' && mkdir -p '${REMOTE_SHOT_DIR}'" || true
  set +e
  ssh_px "E2E_VMID='${VMID}' E2E_SHOT_DIR='${REMOTE_SHOT_DIR}' python3 ${E2E_REMOTE_DIR}/e2e-reinstall-boot-dvd.py" 2>&1 | tee -a "${LOG}"
  local boot_ec=${PIPESTATUS[0]}
  set -e
  [[ "${boot_ec}" -eq 0 ]] || return "${boot_ec}"
  right "live desktop / Calamares Welcome reached (attempt ${attempt})"

  phase "ensure-english-attempt-${attempt}"
  set +e
  ssh_px "E2E_VMID='${VMID}' python3 ${E2E_REMOTE_DIR}/e2e-ensure-english.py" 2>&1 | tee -a "${LOG}"
  local lang_ec=${PIPESTATUS[0]}
  set -e
  if [[ "${lang_ec}" -eq 0 ]]; then
    right "Welcome language English (attempt ${attempt})"
    return 0
  fi
  if [[ "${lang_ec}" -eq 42 ]]; then
    wrong "Welcome language stuck foreign (attempt ${attempt}) — Reset"
    return 42
  fi
  return "${lang_ec}"
}

LANG_ATTEMPTS=0
while true; do
  LANG_ATTEMPTS=$((LANG_ATTEMPTS + 1))
  set +e
  boot_and_english "${LANG_ATTEMPTS}"
  bec=$?
  set -e
  if [[ "${bec}" -eq 0 ]]; then
    break
  fi
  if [[ "${bec}" -eq 42 && "${LANG_ATTEMPTS}" -lt 3 ]]; then
    ssh_px "qm reset ${VMID}" || true
    sleep 5
    continue
  fi
  die "boot/language failed ec=${bec} after ${LANG_ATTEMPTS} attempt(s)"
done

phase "calamares"
set +e
ssh_px "E2E_VMID='${VMID}' E2E_PROFILE='${E2E_PROFILE}' E2E_NO_LUKS='${E2E_NO_LUKS}' E2E_SHOT_DIR='${REMOTE_SHOT_DIR}' python3 ${E2E_REMOTE_DIR}/e2e-calamares-full.py" 2>&1 | tee -a "${LOG}"
cal_ec=${PIPESTATUS[0]}
set -e
if [[ "${cal_ec}" -ne 0 ]]; then
  # Fail pages OCR as "marvinos is installed" / "complete" — only trust INSTALL_DONE.
  if grep -q 'INSTALL_FAIL' "${LOG}"; then
    die "Calamares install failed (see INSTALL_FAIL in log)"
  fi
  if grep -q 'INSTALL_DONE' "${LOG}"; then
    right "Calamares install finished (watcher exit ${cal_ec})"
  else
    die "Calamares driver failed ec=${cal_ec}"
  fi
else
  right "Calamares install + Restart path completed"
fi
if [[ "${E2E_NO_LUKS}" == "1" ]]; then
  if grep -q 'PARTITIONS_NO_LUKS_LEFT\|PARTITIONS_NO_LUKS' "${LOG}"; then
    right "Partitions: Encrypt unchecked (E2E_NO_LUKS=1)"
  else
    wrong "E2E_NO_LUKS set but partitions path did not log NO_LUKS"
  fi
fi

# Block guest egress before first-boot setup so plant cannot fall back to network.
if [[ "${E2E_BLOCK_GUEST_NET:-1}" == "1" && -n "${GUEST_MAC}" ]]; then
  phase "block-guest-net"
  block_guest_net
  right "guest egress blocked for MAC ${GUEST_MAC} (offline setup)"
fi

# If still on finished page, kick reboot (does not eject media)
phase "kick-reboot"
set +e
ssh_px "E2E_VMID='${VMID}' python3 ${E2E_REMOTE_DIR}/e2e-kick-reboot.py" 2>&1 | tee -a "${LOG}"
set -e
right "post-install reboot kicked (ISO left attached)"

phase "postinstall-watch"
set +e
# Run watch with timeout ~45 min
ssh_px "E2E_VMID='${VMID}' E2E_PROFILE='${E2E_PROFILE}' E2E_NO_LUKS='${E2E_NO_LUKS}' E2E_SHOT_DIR='${REMOTE_SHOT_DIR}' timeout 2700 python3 ${E2E_REMOTE_DIR}/e2e-postinstall-luks-watch.py" 2>&1 | tee -a "${LOG}"
post_ec=${PIPESTATUS[0]}
set -e
if grep -q 'FALSE_LUKS_SPLASH' "${LOG}"; then
  die "non-LUKS install showed false LUKS unlock splash"
fi
if [[ "${E2E_NO_LUKS}" == "1" ]]; then
  if grep -q 'LUKS_UNLOCK' "${LOG}"; then
    die "non-LUKS install still hit LUKS_UNLOCK"
  fi
  right "non-LUKS: no unlock splash across postinstall boots"
elif grep -q 'LUKS_UNLOCK' "${LOG}"; then
  right "LUKS unlock banner observed (passphrase accepted)"
fi
if grep -q 'READY_FOR_USER' "${LOG}"; then
  if [[ "${E2E_PROFILE}" == "headless" ]]; then
    right "headless console ready (three-reboot path)"
  else
    right "GDM login reached (three-reboot path)"
  fi
elif [[ "${post_ec}" -eq 0 ]]; then
  right "postinstall watch exited 0"
else
  die "postinstall watch failed/timeout ec=${post_ec} (no READY_FOR_USER)"
fi

phase "verify-guest"
# Allow guest SSH / probe traffic for assertions
restore_guest_net
# Re-enable Proxmox NIC link if offline e2e used link_down=1
if [[ -n "${GUEST_MAC}" ]]; then
  ssh_px "qm config ${VMID}" | grep -q 'link_down=1' && \
    ssh_px "qm set ${VMID} -net0 virtio=${GUEST_MAC},bridge=vmbr0,tag=40" || true
fi
# Prefer live DHCP address for this MAC (default .153 drifts).
# Idle GDM guests often miss ARP until a ping sweep fills neigh.
if [[ -n "${GUEST_MAC}" ]]; then
  discovered=""
  # DHCP can take a bit after the offline egress block is lifted.
  for _try in 1 2 3 4 5 6; do
    discovered="$(ssh_px "mac='${GUEST_MAC,,}'; ip=\$(ip -4 neigh show | awk -v m=\"\$mac\" 'tolower(\$5)==m && \$NF ~ /REACHABLE|STALE|DELAY|PROBE/ {print \$1; exit}'); if [ -z \"\$ip\" ]; then for i in \$(seq 1 254); do ping -c1 -W1 10.9.0.\$i >/dev/null 2>&1 & done; wait; sleep 1; ip=\$(ip -4 neigh show | awk -v m=\"\$mac\" 'tolower(\$5)==m && \$NF ~ /REACHABLE|STALE|DELAY|PROBE/ {print \$1; exit}'); fi; printf '%s' \"\$ip\"" || true)"
    [[ -n "${discovered}" ]] && break
    sleep 5
  done
  if [[ -n "${discovered}" ]]; then
    GUEST_HOST="${discovered}"
    right "discovered guest IP ${GUEST_HOST} via MAC ${GUEST_MAC}"
  else
    wrong "could not discover guest IP for MAC ${GUEST_MAC}"
  fi
fi
VERIFY_OUT="${OUT_DIR}/e2e-verify-${STAMP}.txt"
set +e
E2E_GUEST_HOST="${GUEST_HOST}" E2E_EXPECTED_PROFILE="${E2E_PROFILE}" bash "${ROOT}/scripts/e2e-verify-guest.sh" "${VERIFY_OUT}" 2>&1 | tee -a "${LOG}" "${REPORT}"
ver_ec=${PIPESTATUS[0]}
set -e
cat "${VERIFY_OUT}" >>"${REPORT}" || true
if [[ "${ver_ec}" -eq 0 ]]; then
  right "guest log assertions passed"
else
  wrong "guest log assertions failed (see verify section)"
  # Still produce summary; do not hide verify details
fi

# Classify a few known signals from logs into rights/wrongs
if grep -q 'offline-bundle-installed present\|PASS: offline-bundle' "${REPORT}" "${VERIFY_OUT}" 2>/dev/null; then
  right "offline plant marker confirmed"
fi
if grep -q 'no ollama pull\|PASS: no ollama pull' "${REPORT}" "${VERIFY_OUT}" 2>/dev/null; then
  right "models skipped pull (offline)"
fi
if grep -q 'ollama pull occurred\|FAIL: ollama pull' "${REPORT}" "${VERIFY_OUT}" 2>/dev/null; then
  wrong "models were pulled from network"
fi
if grep -q 'Safe to remove install media\|Keep install media' "${LOG}" 2>/dev/null; then
  right "keep/safe-media messaging observed in guest automation path"
fi

if [[ "${ver_ec}" -ne 0 ]]; then
  finish 1
fi
finish 0
