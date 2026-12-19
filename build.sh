#!/usr/bin/env bash
# MarvinOS — build a Debian live ISO (GNOME + marvinos-desktop; Calamares installer).
#
# Usage:
#   ./build.sh              # full pipeline → ISO
#   ./build.sh prepare      # stage marvinos-desktop .deb + installer configs
#   ./build.sh configure    # up through live-build config
#   ./build.sh iso          # full build (requires sudo)
#   ./build.sh clean        # wipe work/ and generated artwork
#
# Defaults: Debian trixie + GNOME + MarvinOS AIFS (marvinos-desktop).
# LUKS+Btrfs are Calamares defaults. Optional Flathub / Snap / non-free firmware
# are asked in the installer.
#
# After installing from the ISO, first boot still needs:
#   sudo marvinos-setup
# That may install/replace the NVIDIA driver (see Desktop/Finish-MarvinOS-Setup.txt).
# Historical rebranding: see archive/rebranding/README.md
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${ROOT}"
# Real project tree (before any space-safe bind-mount re-exec). Used so
# prepare-installer can still find ../fitlab-core-main/dist for the .deb.
: "${MARVINOS_PROJECT_ROOT:=${ROOT}}"
export MARVINOS_PROJECT_ROOT

# shellcheck source=/dev/null
source "${ROOT}/config.env"

: "${DESKTOP:=gnome}"
: "${DEBIAN_SUITE:=trixie}"

STAGE="${1:-iso}"

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "error: missing dependency: $1" >&2
    echo "  hint: sudo apt-get install -y live-build rsync squashfs-tools xorriso isolinux syslinux-common" >&2
    exit 1
  }
}

run_prepare() {
  bash "${ROOT}/scripts/prepare-installer.sh"
}

run_configure() {
  run_prepare
  need_cmd lb
  need_cmd rsync
  bash "${ROOT}/scripts/configure-live-build.sh"
}

ensure_nospaces_root() {
  if ! echo "${ROOT}" | grep -qs ' '; then
    return 0
  fi
  local alt="${MARVINOS_BUILD_ROOT:-}"
  if [[ -z "${alt}" ]]; then
    if [[ -n "${XDG_CACHE_HOME:-}" ]]; then
      alt="${XDG_CACHE_HOME}/marvinos-build"
    else
      alt="/var/tmp/marvinos-build"
    fi
  fi
  echo "==> Path contains spaces; using bind-mount build root: ${alt}" >&2
  need_cmd sudo
  sudo mkdir -p "${alt}"
  if ! findmnt "${alt}" >/dev/null 2>&1; then
    sudo mount --bind "${ROOT}" "${alt}"
  fi
  if echo "${alt}" | grep -qs ' '; then
    echo "error: MARVINOS_BUILD_ROOT still contains spaces: ${alt}" >&2
    exit 1
  fi
  export MARVINOS_PROJECT_ROOT="${ROOT}"
  export MARVINOS_REEXECED=1
  cd "${alt}"
  exec bash "${alt}/build.sh" "${STAGE}"
}

run_iso() {
  if [[ "${MARVINOS_REEXECED:-0}" != "1" ]]; then
    ensure_nospaces_root
  fi

  run_configure
  need_cmd sudo

  echo "==> Building ISO (this takes a while; needs root for chroot)"
  echo "    desktop=${DESKTOP} suite=${DEBIAN_SUITE}"
  echo "    work dir: ${ROOT}/work"
  echo "    pwd: $(pwd)"
  mkdir -p "${ROOT}/out"

  # Re-sync includes right before lb build so edits after configure are not stale.
  if [[ -d "${ROOT}/config/includes.chroot" && -d "${ROOT}/work/config/includes.chroot" ]]; then
    echo "==> Refreshing work/config/includes.chroot from config/"
    rsync -a --delete "${ROOT}/config/includes.chroot/" "${ROOT}/work/config/includes.chroot/"
  fi

  (
    cd "${ROOT}/work"
    if echo "$(pwd)" | grep -qs ' '; then
      echo "error: work directory pwd still contains spaces: $(pwd)" >&2
      exit 1
    fi
    sudo lb build 2>&1 | tee -a "${ROOT}/out/build.log"
  )

  shopt -s nullglob
  local found=0
  local stamp uploaded=""
  stamp="$(date -u +%Y%m%d-%H%M%S)"
  for iso in "${ROOT}/work"/*.iso; do
    local dest
    # Always version with UTC stamp so Proxmox/VM CD never reuses a stale name.
    dest="${ROOT}/out/MarvinOS-${DISTRO_VERSION}-${DEBIAN_SUITE}-${ARCH}-${stamp}.iso"
    cp -f "${iso}" "${dest}"
    ln -sfn "$(basename "${dest}")" "${ROOT}/out/MarvinOS-latest.iso"
    # Keep unstamped alias for scripts that expect the old name
    cp -f "${dest}" "${ROOT}/out/MarvinOS-${DISTRO_VERSION}-${DEBIAN_SUITE}-${ARCH}.iso"
    ls -lh "${dest}"
    uploaded="${dest}"
    found=1
  done
  shopt -u nullglob

  if [[ "${found}" -eq 0 ]]; then
    echo "error: build finished but no .iso found under work/" >&2
    echo "       see out/build.log" >&2
    exit 1
  fi

  echo "==> Done. ISO(s) in out/"
  echo "    primary: $(basename "${uploaded}")"

  echo "==> Splitting ISO into parts under 2 GiB"
  bash "${ROOT}/scripts/split-iso-parts.sh" "${uploaded}"

  # Deploy to Proxmox ISO store (override with MARVINOS_ISO_SCP_TARGET= to disable/change)
  : "${MARVINOS_ISO_SCP_TARGET:=root@10.9.0.54:/var/lib/vz/template/iso/}"
  if [[ -n "${MARVINOS_ISO_SCP_TARGET}" ]]; then
    local iso_name alias_name remote_host remote_dir iso_bytes remote_avail
    iso_name="$(basename "${uploaded}")"
    alias_name="MarvinOS-${DISTRO_VERSION}-${DEBIAN_SUITE}-${ARCH}.iso"
    remote_host="${MARVINOS_ISO_SCP_TARGET%%:*}"
    remote_dir="${MARVINOS_ISO_SCP_TARGET#*:}"
    remote_dir="${remote_dir%/}"
    iso_bytes="$(stat -c %s "${uploaded}")"
    remote_avail="$(ssh -o StrictHostKeyChecking=accept-new "${remote_host}" "df -PB1 $(printf '%q' "${remote_dir}") | awk 'NR==2{print \$4}'")"
    if [[ "${remote_avail}" -lt $((iso_bytes + 512*1024*1024)) ]]; then
      echo "==> Proxmox ISO store is short on space; removing the previous MarvinOS ISO first"
      ssh -o StrictHostKeyChecking=accept-new "${remote_host}" \
        "ISO_DIR=$(printf '%q' "${remote_dir}") bash -s" <<'REMOTE'
set -euo pipefail
cd "${ISO_DIR}"
rm -f MarvinOS*.iso
REMOTE
    fi
    echo "==> Copying new ISO to ${MARVINOS_ISO_SCP_TARGET}"
    scp -o StrictHostKeyChecking=accept-new "${uploaded}" "${MARVINOS_ISO_SCP_TARGET}"
    echo "    uploaded ${iso_name}"

    # Keep only the ISO under test on the Proxmox store: point stable alias
    # names at the new image and delete every other MarvinOS*.iso.
    remote_host="${MARVINOS_ISO_SCP_TARGET%%:*}"
    remote_dir="${MARVINOS_ISO_SCP_TARGET#*:}"
    remote_dir="${remote_dir%/}"
    echo "==> Pruning older MarvinOS ISOs on ${remote_host}:${remote_dir} (keep ${iso_name})"
    ssh -o StrictHostKeyChecking=accept-new "${remote_host}" \
      "ISO_DIR=$(printf '%q' "${remote_dir}") KEEP=$(printf '%q' "${iso_name}") ALIAS=$(printf '%q' "${alias_name}") bash -s" <<'REMOTE'
set -euo pipefail
cd "${ISO_DIR}"
[[ -f "${KEEP}" ]] || { echo "error: missing ${ISO_DIR}/${KEEP}" >&2; exit 1; }
ln -sfn "${KEEP}" "${ALIAS}"
ln -sfn "${KEEP}" MarvinOS-latest.iso
for f in MarvinOS*.iso; do
  [[ -e "$f" || -L "$f" ]] || continue
  base=$(basename "$f")
  case "$base" in
    "$KEEP"|"$ALIAS"|MarvinOS-latest.iso) continue ;;
  esac
  echo "    rm ${base}"
  rm -f -- "$base"
done
echo "    remaining:"
ls -lt MarvinOS*.iso
REMOTE
  fi

  # GitHub rolling release (split parts — asset limit 2 GiB). Channels:
  #   main → stable, daily-builds → daily. Set MARVINOS_GH_RELEASE=0 to skip.
  #   Force channel with MARVINOS_GH_RELEASE_CHANNEL=stable|daily.
  local gh_branch
  gh_branch="$(git -C "${ROOT}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
  if [[ "${MARVINOS_GH_RELEASE:-}" == "0" ]]; then
    echo "==> GitHub release skipped (MARVINOS_GH_RELEASE=0)"
  elif [[ -n "${MARVINOS_GH_RELEASE_CHANNEL:-}" ]] || [[ "${gh_branch}" == "main" || "${gh_branch}" == "daily-builds" ]]; then
    if command -v gh >/dev/null 2>&1; then
      bash "${ROOT}/scripts/publish-github-release.sh" "${uploaded}"
    else
      echo "==> GitHub release skipped (gh CLI not installed)"
    fi
  else
    echo "==> GitHub release skipped (branch ${gh_branch}; use main/daily-builds or set MARVINOS_GH_RELEASE_CHANNEL)"
  fi
}

run_clean() {
  echo "==> Cleaning work tree"
  # Prefer the no-spaces bind root when the project path has spaces (live-build /
  # root-owned caches under work/ need sudo either way).
  local clean_root="${ROOT}"
  if echo "${ROOT}" | grep -qs ' '; then
    local alt="${MARVINOS_BUILD_ROOT:-}"
    if [[ -z "${alt}" ]]; then
      if [[ -n "${XDG_CACHE_HOME:-}" ]]; then
        alt="${XDG_CACHE_HOME}/marvinos-build"
      else
        alt="/var/tmp/marvinos-build"
      fi
    fi
    if findmnt "${alt}" >/dev/null 2>&1 || [[ -d "${alt}/work" ]]; then
      clean_root="${alt}"
    fi
  fi
  if [[ -d "${clean_root}/work" ]]; then
    need_cmd sudo
    if command -v lb >/dev/null 2>&1; then
      (cd "${clean_root}/work" && sudo lb clean --all) 2>/dev/null || true
    fi
    sudo find "${clean_root}/work" -mindepth 1 -maxdepth 1 -exec rm -rf {} +
  fi
  sudo rm -f "${ROOT}/out"/*.iso "${ROOT}/out"/build.log 2>/dev/null || true
  rm -f "${ROOT}/iso-parts"/*.iso.part* "${ROOT}/iso-parts"/MD5SUMS "${ROOT}/iso-parts"/*.iso 2>/dev/null || true
  if [[ "${clean_root}" != "${ROOT}" ]]; then
    sudo rm -f "${clean_root}/out"/*.iso "${clean_root}/out"/build.log 2>/dev/null || true
  fi
  echo "==> Clean complete"
}

print_help() {
  sed -n '2,16p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'
}

case "${STAGE}" in
  -h|--help|help) print_help ;;
  prepare)        run_prepare ;;
  configure)      run_configure ;;
  iso|build|all)  run_iso ;;
  clean)          run_clean ;;
  branding|artwork|scrub)
    echo "Rebranding stages were archived. See archive/rebranding/README.md" >&2
    exit 1
    ;;
  *)
    echo "unknown stage: ${STAGE}" >&2
    print_help
    exit 1
    ;;
esac
