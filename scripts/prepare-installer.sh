#!/usr/bin/env bash
# Stage MarvinOS AIFS (marvinos-desktop) + ensure Calamares installer assets exist.
#
# After the Debian install, users must still run: sudo marvinos-setup
# That step may install/replace the NVIDIA driver (see AGENTS.md / skel Desktop note).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# When build.sh re-execs under a no-spaces bind mount, ROOT is /var/tmp/... but
# the sibling AIFS tree still lives next to the real project path.
PROJECT_ROOT="${MARVINOS_PROJECT_ROOT:-${ROOT}}"
# shellcheck source=/dev/null
source "${ROOT}/config.env"

# MarvinOS AIFS package path (MARVINOS_DESKTOP_DEB preferred; FITLAB_DEB kept as alias)
: "${MARVINOS_DESKTOP_DEB:=${FITLAB_DEB:-vendor/marvinos-desktop.deb}}"
if [[ "${MARVINOS_DESKTOP_DEB}" != /* ]]; then
  MARVINOS_DESKTOP_DEB="${ROOT}/${MARVINOS_DESKTOP_DEB}"
fi
AIFS_SRC_DIR="${MARVINOS_AIFS_SOURCE_DIR:-${FITLAB_SOURCE_DIR:-../MarvinOS-AIFS}}"
if [[ "${AIFS_SRC_DIR}" != /* ]]; then
  # Prefer sibling of the real project tree (not the bind-mount path).
  if [[ -d "${PROJECT_ROOT}/${AIFS_SRC_DIR}" ]]; then
    AIFS_SRC_DIR="${PROJECT_ROOT}/${AIFS_SRC_DIR}"
  else
    AIFS_SRC_DIR="${ROOT}/${AIFS_SRC_DIR}"
  fi
fi
# Resolve .. segments
AIFS_SRC_DIR="$(cd "${AIFS_SRC_DIR}" 2>/dev/null && pwd || echo "${AIFS_SRC_DIR}")"
: "${MARVINOS_DESKTOP_DEB_SOURCE:=${AIFS_SRC_DIR}/dist}"
echo "    AIFS package source dir: ${MARVINOS_DESKTOP_DEB_SOURCE}"

CHROOT="${ROOT}/config/includes.chroot"
PKGDIR="${CHROOT}/usr/local/share/marvinos/packages"
HOOK_DIR="${ROOT}/config/hooks/normal"

echo "==> Preparing installer (MarvinOS AIFS + Calamares)"

mkdir -p "${ROOT}/vendor" "${PKGDIR}" "${HOOK_DIR}"

# Prefer the newest-version marvinos-desktop deb from the sibling AIFS project.
# Compare package Version, not only mtime, so a touched vendor copy cannot
# hide a newer AIFS dist build.
latest=""
latest_ver=""
shopt -s nullglob
for cand in "${MARVINOS_DESKTOP_DEB_SOURCE}"/marvinos-desktop_*_amd64.deb; do
  cand_ver=""
  if command -v dpkg-deb >/dev/null 2>&1; then
    cand_ver="$(dpkg-deb -f "${cand}" Version 2>/dev/null || true)"
  fi
  if [[ -z "${latest}" ]]; then
    latest="${cand}"
    latest_ver="${cand_ver}"
    continue
  fi
  if [[ -n "${cand_ver}" && -n "${latest_ver}" ]] \
    && command -v dpkg >/dev/null 2>&1 \
    && dpkg --compare-versions "${cand_ver}" gt "${latest_ver}"; then
    latest="${cand}"
    latest_ver="${cand_ver}"
  elif [[ -z "${cand_ver}" || -z "${latest_ver}" ]] && [[ "${cand}" -nt "${latest}" ]]; then
    latest="${cand}"
    latest_ver="${cand_ver}"
  fi
done
shopt -u nullglob
if [[ -n "${latest}" ]]; then
  copy_latest=0
  if [[ ! -f "${MARVINOS_DESKTOP_DEB}" ]]; then
    copy_latest=1
  elif command -v dpkg-deb >/dev/null 2>&1 && command -v dpkg >/dev/null 2>&1; then
    vendor_ver="$(dpkg-deb -f "${MARVINOS_DESKTOP_DEB}" Version 2>/dev/null || true)"
    if [[ -n "${latest_ver}" && -n "${vendor_ver}" ]] \
      && dpkg --compare-versions "${latest_ver}" gt "${vendor_ver}"; then
      copy_latest=1
    elif [[ -z "${latest_ver}" || -z "${vendor_ver}" ]] && [[ "${latest}" -nt "${MARVINOS_DESKTOP_DEB}" ]]; then
      copy_latest=1
    fi
  elif [[ "${latest}" -nt "${MARVINOS_DESKTOP_DEB}" ]]; then
    copy_latest=1
  fi
  if [[ "${copy_latest}" -eq 1 ]]; then
    echo "    updating marvinos-desktop deb from ${latest}"
    cp -f "${latest}" "${MARVINOS_DESKTOP_DEB}"
  else
    echo "    keeping vendor marvinos-desktop.deb (sibling ${latest} is not newer)"
  fi
fi

# Else fetch from GitHub Releases (MarvinOS-online/MarvinOS-AIFS)
if [[ ! -f "${MARVINOS_DESKTOP_DEB}" ]]; then
  : "${MARVINOS_AIFS_REPO:=MarvinOS-online/MarvinOS-AIFS}"
  : "${MARVINOS_AIFS_RELEASE_TAG:=v2026.12.19.1420}"
  echo "    no local deb; fetching from GitHub ${MARVINOS_AIFS_REPO} (${MARVINOS_AIFS_RELEASE_TAG})"
  tmpdir="$(mktemp -d)"
  if command -v gh >/dev/null 2>&1; then
    if [[ "${MARVINOS_AIFS_RELEASE_TAG}" == "latest" ]]; then
      gh release download -R "${MARVINOS_AIFS_REPO}" -p 'marvinos-desktop_*_amd64.deb' -D "${tmpdir}" || true
    else
      gh release download -R "${MARVINOS_AIFS_REPO}" "${MARVINOS_AIFS_RELEASE_TAG}" \
        -p 'marvinos-desktop_*_amd64.deb' -D "${tmpdir}" || true
    fi
  fi
  if [[ -z "$(ls -1t "${tmpdir}"/marvinos-desktop*.deb 2>/dev/null | head -1 || true)" ]]; then
    if [[ -n "${MARVINOS_AIFS_DEB_URL:-}" ]]; then
      curl -fsSL -o "${tmpdir}/marvinos-desktop.deb" "${MARVINOS_AIFS_DEB_URL}" || true
    elif [[ "${MARVINOS_AIFS_RELEASE_TAG}" != "latest" ]]; then
      ver="${MARVINOS_AIFS_RELEASE_TAG#v}"
      url="https://github.com/${MARVINOS_AIFS_REPO}/releases/download/${MARVINOS_AIFS_RELEASE_TAG}/marvinos-desktop_${ver}_amd64.deb"
      echo "    trying direct URL: ${url}"
      curl -fsSL -o "${tmpdir}/marvinos-desktop.deb" "${url}" || true
    fi
  fi
  fetched="$(ls -1t "${tmpdir}"/marvinos-desktop*.deb 2>/dev/null | head -1 || true)"
  if [[ -n "${fetched}" ]]; then
    cp -f "${fetched}" "${MARVINOS_DESKTOP_DEB}"
    echo "    fetched $(basename "${fetched}") → ${MARVINOS_DESKTOP_DEB}"
  fi
  rm -rf "${tmpdir}"
fi

if [[ ! -f "${MARVINOS_DESKTOP_DEB}" ]]; then
  echo "error: marvinos-desktop Debian package not found at ${MARVINOS_DESKTOP_DEB}" >&2
  echo "  Options:" >&2
  echo "    1) Build in AIFS tree: cd ../MarvinOS-AIFS && ./packaging/marvinos-desktop/build-deb.sh" >&2
  echo "    2) Download a GitHub Release asset into vendor/marvinos-desktop.deb" >&2
  echo "       https://github.com/MarvinOS-online/MarvinOS-AIFS/releases" >&2
  echo "       Local next ISO: newest ../MarvinOS-AIFS/dist/marvinos-desktop_*_amd64.deb" >&2
  echo "       (current local file: marvinos-desktop_2026.12.25.0251)" >&2
  echo "       Published GitHub fallback: v2026.12.19.1420" >&2
  echo "    3) Set MARVINOS_AIFS_DEB_URL=https://.../marvinos-desktop_VERSION_amd64.deb" >&2
  echo "    4) Or MARVINOS_AIFS_RELEASE_TAG=v2026.12.19.1420 with gh authenticated" >&2
  exit 1
fi

install -m 0644 "${MARVINOS_DESKTOP_DEB}" "${PKGDIR}/marvinos-desktop.deb"
echo "    staged $(du -h "${PKGDIR}/marvinos-desktop.deb" | awk '{print $1}') marvinos-desktop.deb"
if command -v dpkg-deb >/dev/null 2>&1; then
  echo "    package version: $(dpkg-deb -f "${MARVINOS_DESKTOP_DEB}" Version 2>/dev/null || echo unknown)"
fi

# Stage marvinos-firewall the same way: sibling dist, vendor copy, then Release.
: "${MARVINOS_FIREWALL_DEB:=vendor/marvinos-firewall.deb}"
if [[ "${MARVINOS_FIREWALL_DEB}" != /* ]]; then
  MARVINOS_FIREWALL_DEB="${ROOT}/${MARVINOS_FIREWALL_DEB}"
fi
FW_SRC_DIR="${MARVINOS_FIREWALL_SOURCE_DIR:-../MarvinOS-Firewall}"
if [[ "${FW_SRC_DIR}" != /* ]]; then
  if [[ -d "${PROJECT_ROOT}/${FW_SRC_DIR}" ]]; then
    FW_SRC_DIR="${PROJECT_ROOT}/${FW_SRC_DIR}"
  else
    FW_SRC_DIR="${ROOT}/${FW_SRC_DIR}"
  fi
fi
FW_SRC_DIR="$(cd "${FW_SRC_DIR}" 2>/dev/null && pwd || echo "${FW_SRC_DIR}")"
: "${MARVINOS_FIREWALL_DEB_SOURCE:=${FW_SRC_DIR}/dist}"
echo "    firewall package source dir: ${MARVINOS_FIREWALL_DEB_SOURCE}"
fw_latest="$(ls -1t "${MARVINOS_FIREWALL_DEB_SOURCE}"/marvinos-firewall_*_amd64.deb 2>/dev/null | head -1 || true)"
if [[ -n "${fw_latest}" ]]; then
  if [[ ! -f "${MARVINOS_FIREWALL_DEB}" ]] || [[ "${fw_latest}" -nt "${MARVINOS_FIREWALL_DEB}" ]]; then
    echo "    updating marvinos-firewall deb from ${fw_latest}"
    mkdir -p "$(dirname "${MARVINOS_FIREWALL_DEB}")"
    cp -f "${fw_latest}" "${MARVINOS_FIREWALL_DEB}"
  fi
fi
if [[ ! -f "${MARVINOS_FIREWALL_DEB}" ]]; then
  : "${MARVINOS_FIREWALL_REPO:=MarvinOS-online/MarvinOS-Firewall}"
  : "${MARVINOS_FIREWALL_RELEASE_TAG:=latest}"
  echo "    no local firewall deb; fetching from GitHub ${MARVINOS_FIREWALL_REPO} (${MARVINOS_FIREWALL_RELEASE_TAG})"
  fw_tmpdir="$(mktemp -d)"
  if command -v gh >/dev/null 2>&1; then
    if [[ "${MARVINOS_FIREWALL_RELEASE_TAG}" == "latest" ]]; then
      gh release download -R "${MARVINOS_FIREWALL_REPO}" -p 'marvinos-firewall_*_amd64.deb' -D "${fw_tmpdir}" || true
    else
      gh release download -R "${MARVINOS_FIREWALL_REPO}" "${MARVINOS_FIREWALL_RELEASE_TAG}" \
        -p 'marvinos-firewall_*_amd64.deb' -D "${fw_tmpdir}" || true
    fi
  fi
  if [[ -z "$(ls -1t "${fw_tmpdir}"/marvinos-firewall*.deb 2>/dev/null | head -1 || true)" ]]; then
    if [[ -n "${MARVINOS_FIREWALL_DEB_URL:-}" ]]; then
      curl -fsSL -o "${fw_tmpdir}/marvinos-firewall.deb" "${MARVINOS_FIREWALL_DEB_URL}" || true
    fi
  fi
  fw_fetched="$(ls -1t "${fw_tmpdir}"/marvinos-firewall*.deb 2>/dev/null | head -1 || true)"
  if [[ -n "${fw_fetched}" ]]; then
    mkdir -p "$(dirname "${MARVINOS_FIREWALL_DEB}")"
    cp -f "${fw_fetched}" "${MARVINOS_FIREWALL_DEB}"
    echo "    fetched $(basename "${fw_fetched}") → ${MARVINOS_FIREWALL_DEB}"
  fi
  rm -rf "${fw_tmpdir}"
fi
if [[ ! -f "${MARVINOS_FIREWALL_DEB}" ]]; then
  echo "error: marvinos-firewall Debian package not found at ${MARVINOS_FIREWALL_DEB}" >&2
  echo "  Options:" >&2
  echo "    1) Build in firewall tree: cd ../MarvinOS-Firewall && ./build.sh" >&2
  echo "    2) Copy a package into vendor/marvinos-firewall.deb" >&2
  echo "    3) Set MARVINOS_FIREWALL_DEB_URL=https://.../marvinos-firewall_VERSION_amd64.deb" >&2
  exit 1
fi
install -m 0644 "${MARVINOS_FIREWALL_DEB}" "${PKGDIR}/marvinos-firewall.deb"
echo "    staged $(du -h "${PKGDIR}/marvinos-firewall.deb" | awk '{print $1}') marvinos-firewall.deb"
if command -v dpkg-deb >/dev/null 2>&1; then
  echo "    firewall package version: $(dpkg-deb -f "${MARVINOS_FIREWALL_DEB}" Version 2>/dev/null || echo unknown)"
fi

chmod +x "${CHROOT}/usr/bin/calamares-install-marvinos" 2>/dev/null || true
chmod +x "${CHROOT}/usr/bin/marvinos-rescue" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-live-autostart" 2>/dev/null || true
chmod +x "${CHROOT}/usr/bin/marvinos-finish-setup" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-luks-prep-wipe" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-disable-showpw" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-reboot-after-install" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-remove-live-pkgs" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-ensure-crypttab-initramfs" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-rebuild-initramfs" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-fix-luks-boot" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-auto-setup" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-wait-for-setup" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-install-offline-bundle" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-remove-live-installer" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-apply-extras" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-apply-install-profile" 2>/dev/null || true
chmod +x "${CHROOT}/usr/sbin/marvinos-displaymanager" 2>/dev/null || true
chmod +x "${CHROOT}/usr/share/calamares/helpers/calamares-bootloader-config" 2>/dev/null || true

# Stage NVIDIA .run + EULA, Ollama models, Piper voices onto the ISO (includes.binary).
# Skip with MARVINOS_SKIP_OFFLINE_BUNDLE=1 (e.g. quick rebuilds without 10G+ assets).
if [[ "${MARVINOS_SKIP_OFFLINE_BUNDLE:-0}" != "1" ]]; then
  echo "==> Staging offline bundle (NVIDIA / Ollama / Piper)"
  bash "${ROOT}/scripts/stage-offline-bundle.sh"
else
  echo "==> Skipping offline bundle (MARVINOS_SKIP_OFFLINE_BUNDLE=1)"
fi

# Show-password LD_PRELOAD for Calamares LUKS QLineEdit fields (Qt6 only)
SHOWPW_SRC="${ROOT}/scripts/marvinos-showpw.cpp"
SHOWPW_SO="${CHROOT}/usr/lib/marvinos/libmarvinos-showpw.so"
mkdir -p "${CHROOT}/usr/lib/marvinos"
rm -f "${SHOWPW_SO}"
if [[ -f "${SHOWPW_SRC}" ]] && command -v g++ >/dev/null 2>&1 \
  && pkg-config --exists Qt6Widgets 2>/dev/null; then
  echo "    building libmarvinos-showpw.so (Qt6)"
  # shellcheck disable=SC2046
  g++ -shared -fPIC -O2 -o "${SHOWPW_SO}" "${SHOWPW_SRC}" \
    $(pkg-config --cflags --libs Qt6Widgets) -lpthread
elif [[ -f "${SHOWPW_SRC}" ]]; then
  echo "    WARNING: libmarvinos-showpw.so not built (install qt6-base-dev)" >&2
fi


# Drop legacy FitLab-named hook if present
rm -f "${HOOK_DIR}/0930-install-fitlab.hook.chroot"

# Always install marvinos-desktop into the live/installed squashfs
cat > "${HOOK_DIR}/0930-install-marvinos-desktop.hook.chroot" <<'EOF'
#!/bin/sh
set -e
echo "Installing MarvinOS AIFS (marvinos-desktop) into live system"

DEB=/usr/local/share/marvinos/packages/marvinos-desktop.deb
if [ ! -f "$DEB" ]; then
  echo "WARNING: $DEB missing — marvinos-desktop will not be preinstalled" >&2
  exit 0
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq || true
apt-get install -y "$DEB" || {
  echo "apt install failed; trying with --fix-broken" >&2
  apt-get install -y -f
  apt-get install -y "$DEB"
}

# Keep marvinos-aifs.list enabled (GitHub Pages apt is published). Live-build
# and installed systems use it for post-install `apt upgrade marvinos-desktop`.
# Preflight: curl -fsSIL …/dists/stable/Release — if that fails, do not rebuild.
if [ -f /etc/apt/sources.list.d/marvinos-aifs.list ]; then
  echo "marvinos-aifs.list present (Pages apt upgrades enabled)"
  apt-get update -qq || true
fi

mkdir -p /etc/skel/Desktop
if [ -f /usr/share/applications/calamares-install-marvinos.desktop ]; then
  install -m 0755 /usr/share/applications/calamares-install-marvinos.desktop \
    /etc/skel/Desktop/MarvinOS-Installer.desktop 2>/dev/null || true
  rm -f /etc/skel/Desktop/Install-MarvinOS.desktop
fi
if [ -f /usr/share/applications/marvinos-rescue.desktop ]; then
  install -m 0755 /usr/share/applications/marvinos-rescue.desktop \
    /etc/skel/Desktop/MarvinOS-Rescue.desktop 2>/dev/null || true
fi
if [ -f /usr/share/applications/marvinos-finish-setup.desktop ]; then
  install -m 0755 /usr/share/applications/marvinos-finish-setup.desktop \
    /etc/skel/Desktop/Finish-MarvinOS-Setup.desktop 2>/dev/null || true
fi
# Post-reboot AIFS instructions (also shipped under config/includes.chroot/etc/skel).
if [ -f /etc/skel/Desktop/Finish-MarvinOS-Setup.txt ]; then
  chmod 0644 /etc/skel/Desktop/Finish-MarvinOS-Setup.txt || true
fi

# First-boot reminder unit (installed system only; ConditionKernelCommandLine=!boot=live)
if [ -f /lib/systemd/system/marvinos-setup-firstboot.service ]; then
  systemctl enable marvinos-setup-firstboot.service 2>/dev/null || true
fi

for f in /usr/share/applications/calamares-install-debian.desktop \
         /etc/xdg/autostart/calamares-desktop-icon.desktop; do
  [ -f "$f" ] && rm -f "$f"
done

apt-get install -y --no-install-recommends \
  cryptsetup cryptsetup-initramfs btrfs-progs zenity keyutils gnome-disk-utility || true

echo "marvinos-desktop + installer hook complete."
echo "Reminder: post-install auto-setup (first reboot=driver, second=models, third=login); manual: sudo marvinos-setup"
echo "(or use Desktop → Finish MarvinOS Setup; may install/replace the NVIDIA driver)"
EOF
chmod +x "${HOOK_DIR}/0930-install-marvinos-desktop.hook.chroot"
if [[ -f "${HOOK_DIR}/0931-install-marvinos-firewall.hook.chroot" ]]; then
  chmod +x "${HOOK_DIR}/0931-install-marvinos-firewall.hook.chroot"
fi

# Slim session hook lives in config/hooks/normal/ (rsync'd into work/ by configure)
if [[ -f "${HOOK_DIR}/0940-slim-live-session.hook.chroot" ]]; then
  chmod +x "${HOOK_DIR}/0940-slim-live-session.hook.chroot"
fi

# Ensure packagechooser screenshot exists
BRAND="${CHROOT}/etc/calamares/branding/marvinos"
mkdir -p "${BRAND}"
if [[ ! -f "${BRAND}/chooser.png" ]] && command -v magick >/dev/null 2>&1; then
  magick -size 320x200 "xc:#2b2b2b" -fill white -gravity center -pointsize 22 \
    -annotate 0 'MarvinOS' "PNG32:${BRAND}/chooser.png"
fi

echo "==> Installer preparation done"
echo "    Calamares will ask: non-free firmware / Flathub / Snap"
echo "    Disk wipe page runs after Summary (skip by default)"
echo "    Defaults unchanged: LUKS on, Btrfs root, GNOME + marvinos-desktop"
echo "    After Debian install + reboot: Desktop → Finish MarvinOS Setup"
echo "    or: sudo marvinos-setup"
echo "    WARNING: marvinos-setup may install/replace the NVIDIA/CUDA driver"
echo "             (snapshot + restore via marvinos-restore-nvidia-driver / apt remove)"
