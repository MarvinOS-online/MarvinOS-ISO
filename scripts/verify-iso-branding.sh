#!/usr/bin/env bash
# Fail if the ISO squashfs still exposes Debian logo / "debian 13" branding.
set -euo pipefail
ISO="${1:-}"
[[ -n "${ISO}" && -f "${ISO}" ]] || { echo "usage: $0 path/to/MarvinOS.iso" >&2; exit 2; }
MNT=$(mktemp -d); SQ=$(mktemp -d); trap 'sudo umount "$SQ" 2>/dev/null; sudo umount "$MNT" 2>/dev/null; rmdir "$SQ" "$MNT" 2>/dev/null' EXIT
sudo mount -o loop,ro "${ISO}" "${MNT}"
sudo mount -o loop,ro "${MNT}"/live/*.squashfs "${SQ}"
fail=0
chroot_check() {
  sudo chroot "${SQ}" bash -c "$1"
}
echo "== branding check ${ISO} =="
alt=$(chroot_check 'readlink -f /etc/alternatives/vendor-logos')
echo "vendor-logos -> ${alt}"
[[ "${alt}" == *marvinos-logos* ]] || { echo "FAIL vendor-logos"; fail=1; }
login=$(chroot_check 'readlink -f /etc/alternatives/desktop-login-background')
echo "login-background -> ${login}"
[[ "${login}" == *marvinos* ]] || { echo "FAIL login-background"; fail=1; }
# String hunt in active assets
hits=$(chroot_check '
  set +e
  for f in \
    /usr/share/images/vendor-logos/logo-text-version-64.png \
    /usr/share/images/vendor-logos/logo-64.png \
    /usr/share/desktop-base/debian-logos/logo-text-version-64.png \
    "$(readlink -f /etc/alternatives/desktop-login-background)" \
    /usr/share/desktop-base/ceratopsian-theme/login/background.svg \
    /usr/share/plymouth/themes/ceratopsian/logo.png \
    /usr/share/plymouth/themes/ceratopsian/debian.png \
    /usr/share/plymouth/themes/debian-theme/logo.png
  do
    [ -f "$f" ] || continue
    strings "$f" 2>/dev/null
  done | grep -aiE "debian[[:space:]]*13|\"debian 13\"" | head -20
')
if [[ -n "${hits}" ]]; then
  echo "FAIL debian branding strings:"; echo "${hits}"; fail=1
else
  echo "PASS no debian 13 strings in active vendor/login assets"
fi
gdm=$(chroot_check 'grep -E "picture-uri|logo=" /etc/dconf/db/gdm.d/* /etc/gdm3/greeter.dconf-defaults 2>/dev/null | head -20')
echo "${gdm}"
echo "${gdm}" | grep -qi marvinos && echo "PASS gdm references marvinos" || echo "WARN gdm marvinos refs sparse"

# Live boot splash comes from initrd, not squashfs — must match MarvinOS art.
if command -v unmkinitramfs >/dev/null 2>&1; then
  INITRD=$(ls "${MNT}"/live/initrd.img* 2>/dev/null | head -1 || true)
  if [[ -n "${INITRD}" ]]; then
    IR=$(mktemp -d)
    unmkinitramfs "${INITRD}" "${IR}" >/dev/null 2>&1 || true
    ilogo="${IR}/main/usr/share/plymouth/themes/ceratopsian/logo.png"
    [[ -f "${ilogo}" ]] || ilogo="${IR}/usr/share/plymouth/themes/ceratopsian/logo.png"
    iscript="${IR}/main/usr/share/plymouth/themes/ceratopsian/ceratopsian.script"
    [[ -f "${iscript}" ]] || iscript="${IR}/usr/share/plymouth/themes/ceratopsian/ceratopsian.script"
    slogo="${SQ}/usr/share/plymouth/themes/ceratopsian/logo.png"
    if [[ -f "${ilogo}" ]]; then
      if strings "${ilogo}" 2>/dev/null | grep -qiE 'debian[[:space:]]*13'; then
        echo "FAIL initrd plymouth logo still has debian 13 strings"; fail=1
      else
        echo "PASS initrd plymouth logo has no debian 13 strings"
      fi
      if [[ -f "${slogo}" ]]; then
        im=$(md5sum "${ilogo}" | awk '{print $1}')
        sm=$(md5sum "${slogo}" | awk '{print $1}')
        if [[ "${im}" == "${sm}" ]]; then
          echo "PASS initrd logo.md5 == squashfs logo.md5 (${im})"
        else
          echo "FAIL initrd logo.md5 (${im}) != squashfs (${sm}) — rebuild initramfs after Plymouth swap"
          fail=1
        fi
      fi
    else
      echo "WARN no ceratopsian logo.png inside live initrd"
    fi
    if [[ -f "${iscript}" ]] && grep -qF 'Please wait. The installer is loading.' "${iscript}"; then
      echo "PASS initrd ceratopsian.script has installer-loading wait message"
    else
      echo "FAIL initrd ceratopsian.script missing installer-loading wait message"; fail=1
    fi
    rm -rf "${IR}"
  else
    echo "WARN no live/initrd.img on ISO"
  fi
else
  echo "WARN unmkinitramfs missing; skipped initrd branding check"
fi
exit "${fail}"
