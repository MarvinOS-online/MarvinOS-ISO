#!/usr/bin/env bash
# Generate live-build configuration for MarvinOS.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT}/config.env"

WORK="${ROOT}/work"
mkdir -p "${WORK}"

if ! command -v lb >/dev/null 2>&1; then
  echo "error: live-build (lb) is not installed." >&2
  echo "  sudo apt-get install -y live-build" >&2
  exit 1
fi

echo "==> Configuring live-build in work/"

LIST_DIR="${ROOT}/config/package-lists"
mkdir -p "${LIST_DIR}"

{
  echo "# MarvinOS core tools"
  echo "live-boot"
  echo "live-config"
  echo "live-config-systemd"
  echo "user-setup"
  echo "sudo"
  echo "openssh-server"
  # Couples with openssh; apply-install-profile enables/disables both from Extras.
  echo "fail2ban"
  # Phase one: default-deny host firewall + firmware updates (CLI on every profile).
  echo "nftables"
  echo "fwupd"
  echo "fwupd-amd64-signed"
  # Compressed RAM swap (zramswap.service enabled via includes + services-systemd).
  echo "zram-tools"
  echo "network-manager"
  echo "curl"
  echo "wget"
  echo "ca-certificates"
  echo "initramfs-tools"
  echo "busybox"
  echo "firmware-linux-free"
  # Cleared 80-column MOK password screen after the NVIDIA GUI drops.
  echo "kbd"
  echo "console-setup"
  echo "fbset"
} > "${LIST_DIR}/marvinos-base.list.chroot"

case "${DESKTOP}" in
  xfce)
    cat > "${LIST_DIR}/marvinos-desktop.list.chroot" <<'EOF'
task-xfce-desktop
xfce4
xfce4-terminal
lightdm
firefox-esr
EOF
    ;;
  gnome)
    # Default desktop GNOME set (must stay in sync with marvinos-apply-install-profile
    # DESKTOP_PKGS; headless profile purges GUI packages on the target).
    cat > "${LIST_DIR}/marvinos-desktop.list.chroot" <<'EOF'
gdm3
xserver-xorg
gnome-shell
gnome-session
gnome-settings-daemon
gnome-control-center
nautilus
adwaita-icon-theme
gnome-terminal
gnome-text-editor
gnome-calculator
loupe
file-roller
gnome-system-monitor
gnome-disk-utility
baobab
gnome-logs
gnome-sushi
evince
zenity
yelp
gnome-keyring
libpam-gnome-keyring
gvfs
gvfs-backends
gvfs-fuse
gnome-screenshot
gnome-tweaks
gnome-shell-extensions
gnome-shell-extension-manager
gnome-shell-extension-prefs
gnome-shell-extension-dashtodock
gnome-browser-connector
gnome-software
gnome-software-plugin-deb
gnome-software-plugin-flatpak
gnome-firmware
pkexec
chromium
network-manager
network-manager-gnome
pipewire-audio
wireplumber
dconf-cli
libglib2.0-bin
fonts-cantarell
desktop-base
xwayland
at-spi2-core
EOF
    ;;
  kde)
    cat > "${LIST_DIR}/marvinos-desktop.list.chroot" <<'EOF'
task-kde-desktop
sddm
firefox-esr
EOF
    ;;
  none)
    echo "# console-only" > "${LIST_DIR}/marvinos-desktop.list.chroot"
    ;;
  *)
    echo "error: unknown DESKTOP=${DESKTOP}" >&2
    exit 1
    ;;
esac

if [[ "${INSTALL_CALAMARES}" == "yes" && "${DESKTOP}" != "none" ]]; then
  cat > "${LIST_DIR}/marvinos-installer.list.chroot" <<'EOF'
calamares
calamares-settings-debian
cryptsetup
cryptsetup-initramfs
btrfs-progs
zenity
wmctrl
keyutils
gdisk
dosfstools
os-prober
# UEFI bootloader must be in squashfs — offline Calamares cannot apt-fetch these.
# Without them bootloader-config leaves an empty ESP and the disk fails to boot.
grub-efi
grub-efi-amd64
grub-efi-amd64-bin
grub2-common
efibootmgr
shim-signed
EOF
else
  rm -f "${LIST_DIR}/marvinos-installer.list.chroot"
fi

# MarvinOS AIFS (marvinos-desktop) dependencies — the .deb itself is installed via chroot hook
rm -f "${LIST_DIR}/marvinos-fitlab-deps.list.chroot"
cat > "${LIST_DIR}/marvinos-aifs-deps.list.chroot" <<'EOF'
acl
python3
python3-gi
python3-numpy
python3-venv
gir1.2-gtk-4.0
gir1.2-adw-1
pipewire-bin
wireplumber
pulseaudio-utils
mpv
ffmpeg
espeak-ng
rsync
openssl
zstd
pciutils
iproute2
psmisc
kmod
libpam0g
procps
smartmontools
antiword
libimage-exiftool-perl
EOF

# Firmware / microcode / flatpak / snapd are preinstalled via
# config/package-lists/marvinos-firmware.list.chroot so Extras apt is local.
rm -f "${LIST_DIR}/marvinos-firmware-available.list.chroot"
rm -f "${LIST_DIR}/marvinos-flatpak.list.chroot"

cd "${WORK}"

if [[ "${CLEAN_WORK}" == "yes" ]]; then
  echo "    CLEAN_WORK=yes — removing previous work/config binary chroot caches"
  sudo lb clean --all 2>/dev/null || true
  rm -rf "${WORK}/config" "${WORK}/.build"
fi

# Keep nouveau/nvidia unbound on the live cmdline so a passthrough NVIDIA GPU
# is not claimed before proprietary drivers / marvinos-setup can run.
BOOTAPPEND="boot=live components quiet splash hostname=${LIVE_HOSTNAME} username=${LIVE_USERNAME} modprobe.blacklist=nouveau,nvidia,nvidia_drm,nvidia_modeset,nvidia_uvm nouveau.modeset=0"

lb config \
  --distribution "${DEBIAN_SUITE}" \
  --architectures "${ARCH}" \
  --archive-areas "${DEBIAN_ARCHIVE_AREAS}" \
  --mirror-bootstrap "${MIRROR}" \
  --mirror-chroot "${MIRROR}" \
  --mirror-binary "${MIRROR}" \
  --mirror-chroot-security "${SECURITY_MIRROR}" \
  --mirror-binary-security "${SECURITY_MIRROR}" \
  --linux-flavours amd64 \
  --bootappend-live "${BOOTAPPEND}" \
  --debian-installer none \
  --iso-application "${DISTRO_NAME}" \
  --iso-publisher "${DISTRO_NAME}" \
  --iso-volume "${DISTRO_NAME} ${DISTRO_VERSION}" \
  --image-name "${DISTRO_ID}-${DISTRO_VERSION}-${DEBIAN_SUITE}" \
  --firmware-binary true \
  --firmware-chroot true \
  --updates true \
  --security true \
  --apt-recommends true \
  --win32-loader false

mkdir -p \
  "${WORK}/config/includes.chroot" \
  "${WORK}/config/includes.binary" \
  "${WORK}/config/hooks/normal" \
  "${WORK}/config/package-lists"

# --delete so removed rebranding hooks/includes cannot linger in work/
rsync -a --delete "${ROOT}/config/includes.chroot/" "${WORK}/config/includes.chroot/"
if [[ -d "${ROOT}/config/includes.binary" ]]; then
  rsync -a --delete "${ROOT}/config/includes.binary/" "${WORK}/config/includes.binary/"
else
  rm -rf "${WORK}/config/includes.binary"
  mkdir -p "${WORK}/config/includes.binary"
fi
rsync -a --delete "${ROOT}/config/hooks/" "${WORK}/config/hooks/"
# Custom isolinux/syslinux boot menu labels (MarvinOS Installer)
if [[ -d "${ROOT}/config/bootloaders" ]]; then
  mkdir -p "${WORK}/config/bootloaders"
  rsync -a --delete "${ROOT}/config/bootloaders/" "${WORK}/config/bootloaders/"
fi
# Re-link live-build's stock hooks after --delete (lb config already created them once)
if [[ -d /usr/share/live/build/hooks/normal ]]; then
  mkdir -p "${WORK}/config/hooks/normal"
  for h in /usr/share/live/build/hooks/normal/*.hook.chroot; do
    base="$(basename "$h")"
    # Do not overwrite our numbered MarvinOS hooks if names collide
    [[ -e "${WORK}/config/hooks/normal/${base}" ]] || ln -sfn "$h" "${WORK}/config/hooks/normal/${base}"
  done
fi
if [[ -d /usr/share/live/build/hooks/live ]]; then
  mkdir -p "${WORK}/config/hooks/live"
  for h in /usr/share/live/build/hooks/live/*.hook.chroot; do
    base="$(basename "$h")"
    [[ -e "${WORK}/config/hooks/live/${base}" ]] || ln -sfn "$h" "${WORK}/config/hooks/live/${base}"
  done
fi
rsync -a --delete "${ROOT}/config/package-lists/" "${WORK}/config/package-lists/"

echo "==> live-build configured (suite=${DEBIAN_SUITE}, desktop=${DESKTOP})"
