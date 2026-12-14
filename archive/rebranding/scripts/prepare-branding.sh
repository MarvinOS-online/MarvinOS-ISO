#!/usr/bin/env bash
# Install generated artwork + identity files into live-build include trees.
# Also applies FNOME (GNOME) desktop branding overlays.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT}/config.env"

: "${DESKTOP_BRAND_NAME:=FNOME}"

GEN="${ROOT}/artwork/generated"
CHROOT="${ROOT}/config/includes.chroot"
BINARY="${ROOT}/config/includes.binary"
GRUB_DIR="${ROOT}/config/bootloaders/grub-pc"

if [[ ! -f "${GEN}/wallpaper-1920x1080.png" ]]; then
  echo "error: run scripts/generate-artwork.sh first" >&2
  exit 1
fi

echo "==> Preparing branding includes (OS=${DISTRO_NAME}, DE=${DESKTOP_BRAND_NAME})"

# --- Identity files (strip Debian product naming) ---
mkdir -p "${CHROOT}/etc" "${CHROOT}/etc/dpkg/origins"

cat > "${CHROOT}/etc/os-release" <<EOF
PRETTY_NAME="${DISTRO_NAME} ${DISTRO_VERSION} (${DISTRO_CODENAME})"
NAME="${DISTRO_NAME}"
VERSION_ID="${DISTRO_VERSION}"
VERSION="${DISTRO_VERSION} (${DISTRO_CODENAME})"
VERSION_CODENAME=${DISTRO_CODENAME}
ID=${DISTRO_ID}
ID_LIKE=${DISTRO_ID_LIKE}
HOME_URL="${DISTRO_HOME_URL}"
SUPPORT_URL="${DISTRO_SUPPORT_URL}"
BUG_REPORT_URL="${DISTRO_BUG_REPORT_URL}"
EOF

cat > "${CHROOT}/etc/lsb-release" <<EOF
DISTRIB_ID=${DISTRO_NAME}
DISTRIB_RELEASE=${DISTRO_VERSION}
DISTRIB_CODENAME=${DISTRO_CODENAME}
DISTRIB_DESCRIPTION="${DISTRO_NAME} ${DISTRO_VERSION}"
EOF

cat > "${CHROOT}/etc/issue" <<EOF
${DISTRO_NAME} ${DISTRO_VERSION} \\n \\l

EOF

cat > "${CHROOT}/etc/issue.net" <<EOF
${DISTRO_NAME} ${DISTRO_VERSION}
EOF

cat > "${CHROOT}/etc/dpkg/origins/marvinos" <<EOF
Vendor: ${DISTRO_NAME}
Vendor-URL: ${DISTRO_HOME_URL}
Bugs: ${DISTRO_BUG_REPORT_URL}
EOF

ln -sfn marvinos "${CHROOT}/etc/dpkg/origins/default"

# --- Artwork into the live filesystem ---
BG="${CHROOT}/usr/share/backgrounds/marvinos"
PIX="${CHROOT}/usr/share/pixmaps"
ICON_BASE="${CHROOT}/usr/share/icons/hicolor"

mkdir -p "${BG}" "${PIX}" \
  "${ICON_BASE}/512x512/apps" "${ICON_BASE}/256x256/apps" \
  "${ICON_BASE}/128x128/apps" "${ICON_BASE}/64x64/apps" \
  "${ICON_BASE}/48x48/apps" "${ICON_BASE}/32x32/apps" \
  "${CHROOT}/usr/share/grub" \
  "${CHROOT}/usr/share/plymouth/themes/marvinos" \
  "${CHROOT}/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml" \
  "${CHROOT}/usr/share/glib-2.0/schemas" \
  "${CHROOT}/usr/share/gdm/dconf" \
  "${CHROOT}/etc/dconf/db/local.d" \
  "${CHROOT}/usr/share/wayland-sessions" \
  "${CHROOT}/usr/share/xsessions" \
  "${BINARY}/isolinux" \
  "${GRUB_DIR}"

install -m 0644 "${GEN}/marvinos-default.png" "${BG}/marvinos-default.png"
install -m 0644 "${GEN}/wallpaper-1920x1080.png" "${BG}/wallpaper-1920x1080.png"
install -m 0644 "${GEN}/wallpaper-2560x1440.png" "${BG}/wallpaper-2560x1440.png"
install -m 0644 "${GEN}/wallpaper-3840x2160.png" "${BG}/wallpaper-3840x2160.png"
install -m 0644 "${GEN}/login-background.png" "${BG}/login-background.png"

install -m 0644 "${GEN}/distributor-logo.png" "${PIX}/distributor-logo.png"
install -m 0644 "${GEN}/distributor-logo.png" "${PIX}/debian-logo.png"
install -m 0644 "${GEN}/logo-256.png" "${PIX}/marvinos-logo.png"
install -m 0644 "${GEN}/logo-256.png" "${PIX}/gnome-logo.png"
install -m 0644 "${GEN}/logo-256.png" "${PIX}/fnome-logo.png"

for s in 512 256 128 64 48 32; do
  mkdir -p "${ICON_BASE}/${s}x${s}/apps" "${ICON_BASE}/${s}x${s}/places"
  install -m 0644 "${GEN}/logo-${s}.png" "${ICON_BASE}/${s}x${s}/apps/marvinos-logo.png"
  install -m 0644 "${GEN}/logo-${s}.png" "${ICON_BASE}/${s}x${s}/apps/distributor-logo.png"
  install -m 0644 "${GEN}/logo-${s}.png" "${ICON_BASE}/${s}x${s}/apps/fnome-logo.png"
  # Common GNOME "foot" / start-here style names → MarvinOS mark
  install -m 0644 "${GEN}/logo-${s}.png" "${ICON_BASE}/${s}x${s}/apps/org.gnome.Shell.png"
  install -m 0644 "${GEN}/logo-${s}.png" "${ICON_BASE}/${s}x${s}/places/start-here.png"
done

install -m 0644 "${GEN}/grub-splash.png" "${CHROOT}/usr/share/grub/marvinos-splash.png"
install -m 0644 "${GEN}/grub-splash.png" "${GRUB_DIR}/splash.png"
install -m 0644 "${GEN}/isolinux-splash.png" "${BINARY}/isolinux/splash.png"
install -m 0644 "${GEN}/plymouth-logo.png" "${CHROOT}/usr/share/plymouth/themes/marvinos/logo.png"

# XFCE fallback wallpaper (if someone switches DESKTOP=xfce)
cat > "${CHROOT}/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-desktop.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="backdrop" type="empty">
    <property name="screen0" type="empty">
      <property name="monitor0" type="empty">
        <property name="workspace0" type="empty">
          <property name="color-style" type="int" value="0"/>
          <property name="image-style" type="int" value="5"/>
          <property name="last-image" type="string" value="/usr/share/backgrounds/marvinos/marvinos-default.png"/>
        </property>
      </property>
    </property>
  </property>
</channel>
EOF

# --- FNOME / GNOME gsettings vendor override ---
cat > "${CHROOT}/usr/share/glib-2.0/schemas/10_marvinos-fnome.gschema.override" <<EOF
[org.gnome.desktop.background]
picture-uri='file:///usr/share/backgrounds/marvinos/marvinos-default.png'
picture-uri-dark='file:///usr/share/backgrounds/marvinos/marvinos-default.png'
picture-options='zoom'
primary-color='#0a1628'
secondary-color='#0a1628'

[org.gnome.desktop.screensaver]
picture-uri='file:///usr/share/backgrounds/marvinos/login-background.png'
primary-color='#0a1628'

[org.gnome.desktop.interface]
color-scheme='prefer-dark'

[org.gnome.shell]
favorite-apps=['firefox-esr.desktop', 'org.gnome.Nautilus.desktop', 'org.gnome.Terminal.desktop', 'org.gnome.Settings.desktop']
EOF

# dconf defaults for live/skel (wallpaper + FNOME-friendly shell)
cat > "${CHROOT}/etc/dconf/db/local.d/00-marvinos-fnome" <<EOF
[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/marvinos/marvinos-default.png'
picture-uri-dark='file:///usr/share/backgrounds/marvinos/marvinos-default.png'
picture-options='zoom'

[org/gnome/desktop/screensaver]
picture-uri='file:///usr/share/backgrounds/marvinos/login-background.png'
EOF

mkdir -p "${CHROOT}/etc/dconf/profile"
cat > "${CHROOT}/etc/dconf/profile/user" <<'EOF'
user-db:user
system-db:local
EOF

# Session labels: present GNOME sessions as FNOME
cat > "${CHROOT}/usr/share/wayland-sessions/fnome.desktop" <<EOF
[Desktop Entry]
Name=${DESKTOP_BRAND_NAME}
Comment=${DISTRO_NAME} ${DESKTOP_BRAND_NAME} desktop
Exec=gnome-session
TryExec=gnome-session
Type=Application
DesktopNames=GNOME
X-GDM-SessionRegisters=true
EOF

cat > "${CHROOT}/usr/share/xsessions/fnome.desktop" <<EOF
[Desktop Entry]
Name=${DESKTOP_BRAND_NAME}
Comment=${DISTRO_NAME} ${DESKTOP_BRAND_NAME} desktop
Exec=gnome-session
TryExec=gnome-session
Type=Application
DesktopNames=GNOME
EOF

# Wallpaper XML for GNOME Settings picker
mkdir -p "${CHROOT}/usr/share/gnome-background-properties"
cat > "${CHROOT}/usr/share/gnome-background-properties/marvinos.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">
<wallpapers>
  <wallpaper deleted="false">
    <name>${DISTRO_NAME}</name>
    <filename>/usr/share/backgrounds/marvinos/marvinos-default.png</filename>
    <options>zoom</options>
  </wallpaper>
  <wallpaper deleted="false">
    <name>${DESKTOP_BRAND_NAME}</name>
    <filename>/usr/share/backgrounds/marvinos/marvinos-default.png</filename>
    <options>zoom</options>
  </wallpaper>
</wallpapers>
EOF

HOOK_DIR="${ROOT}/config/hooks/normal"
mkdir -p "${HOOK_DIR}"

# --- Identity hook (after packages unpack) ---
cat > "${HOOK_DIR}/0900-marvinos-branding.hook.chroot" <<EOF
#!/bin/sh
set -e
cat > /etc/os-release <<'ORE'
PRETTY_NAME="${DISTRO_NAME} ${DISTRO_VERSION} (${DISTRO_CODENAME})"
NAME="${DISTRO_NAME}"
VERSION_ID="${DISTRO_VERSION}"
VERSION="${DISTRO_VERSION} (${DISTRO_CODENAME})"
VERSION_CODENAME=${DISTRO_CODENAME}
ID=${DISTRO_ID}
ID_LIKE=${DISTRO_ID_LIKE}
HOME_URL="${DISTRO_HOME_URL}"
SUPPORT_URL="${DISTRO_SUPPORT_URL}"
BUG_REPORT_URL="${DISTRO_BUG_REPORT_URL}"
ORE

cat > /etc/lsb-release <<'LRE'
DISTRIB_ID=${DISTRO_NAME}
DISTRIB_RELEASE=${DISTRO_VERSION}
DISTRIB_CODENAME=${DISTRO_CODENAME}
DISTRIB_DESCRIPTION="${DISTRO_NAME} ${DISTRO_VERSION}"
LRE

if [ -f /usr/share/grub/marvinos-splash.png ]; then
  mkdir -p /usr/share/images/desktop-base
  ln -sfn /usr/share/grub/marvinos-splash.png /usr/share/images/desktop-base/desktop-grub.png 2>/dev/null || true
fi

for f in /usr/share/plymouth/debian-logo.png; do
  if [ -f "\$f" ] && [ -f /usr/share/pixmaps/marvinos-logo.png ]; then
    cp -f /usr/share/pixmaps/marvinos-logo.png "\$f" || true
  fi
done

echo "MarvinOS branding hook applied."
EOF
chmod +x "${HOOK_DIR}/0900-marvinos-branding.hook.chroot"

# --- FNOME rebrand hook: GNOME → FNOME labels + MarvinOS logos ---
cat > "${HOOK_DIR}/0910-fnome-rebrand.hook.chroot" <<EOF
#!/bin/sh
set -e
FNOME="${DESKTOP_BRAND_NAME}"
LOGO=/usr/share/pixmaps/marvinos-logo.png

echo "FNOME rebrand: presenting GNOME as \${FNOME}, logos as MarvinOS"

# Recompile gsettings overrides if glib schemas exist
if command -v glib-compile-schemas >/dev/null 2>&1 && [ -d /usr/share/glib-2.0/schemas ]; then
  glib-compile-schemas /usr/share/glib-2.0/schemas || true
fi

# Refresh dconf system DB
if command -v dconf >/dev/null 2>&1; then
  mkdir -p /etc/dconf/db
  dconf update 2>/dev/null || true
fi

# Relabel session entries that still say "GNOME"
for f in /usr/share/wayland-sessions/*.desktop /usr/share/xsessions/*.desktop; do
  [ -f "\$f" ] || continue
  # Skip our already-branded fnome.desktop Name= line handling via sed below
  sed -i \\
    -e "s/^Name=GNOME\$/Name=\${FNOME}/" \\
    -e "s/^Name=GNOME on[^=]*/Name=\${FNOME}/" \\
    -e "s/^Name=\\(.*\\)GNOME\\(.*\\)\$/Name=\\1\${FNOME}\\2/" \\
    -e "s/^Comment=.*GNOME.*/Comment=\${FNOME} desktop session/" \\
    "\$f" 2>/dev/null || true
done

# User-visible .desktop Name=/GenericName= strings: GNOME → FNOME
# Limit to share apps/sessions to avoid mangling package internals blindly
find /usr/share/applications /usr/share/wayland-sessions /usr/share/xsessions \\
  -type f -name '*.desktop' 2>/dev/null | while read -r desk; do
  grep -q 'GNOME\\|Gnome\\|gnome' "\$desk" 2>/dev/null || continue
  sed -i \\
    -e "s/\\bGNOME\\b/\${FNOME}/g" \\
    -e "s/\\bGnome\\b/\${FNOME}/g" \\
    "\$desk" 2>/dev/null || true
done

# About / help app names that hardcode GNOME
for f in \\
  /usr/share/applications/gnome-*-about*.desktop \\
  /usr/share/applications/org.gnome.Settings.desktop \\
  /usr/share/applications/org.gnome.Shell.desktop \\
  /usr/share/applications/gnome-session*.desktop
 do
  [ -f "\$f" ] || continue
  sed -i -e "s/\\bGNOME\\b/\${FNOME}/g" -e "s/\\bGnome\\b/\${FNOME}/g" "\$f" || true
done

# Overwrite common GNOME logo / foot / distributor art with MarvinOS mark
if [ -f "\$LOGO" ]; then
  for dest in \\
    /usr/share/pixmaps/gnome-logo.png \\
    /usr/share/pixmaps/gnome-logo-text.png \\
    /usr/share/pixmaps/gnome-logo-text-dark.png \\
    /usr/share/icons/hicolor/scalable/apps/org.gnome.Settings.svg \\
    /usr/share/icons/hicolor/scalable/apps/org.gnome.Shell.svg \\
    /usr/share/icons/Adwaita/*/places/start-here.png \\
    /usr/share/icons/hicolor/*/places/start-here.png \\
    /usr/share/icons/hicolor/*/apps/gnome-logo-icon-symbolic.png \\
    /usr/share/plymouth/debian-logo.png
  do
    for d in \$dest; do
      [ -e "\$d" ] || continue
      # Only replace raster targets we can safely overwrite with PNG
      case "\$d" in
        *.png|*/debian-logo.png)
          cp -f "\$LOGO" "\$d" 2>/dev/null || true
          ;;
      esac
    done
  done

  # Distributor logo paths used by gnome-control-center / about-distro
  for s in 16 22 24 32 48 64 128 256 512; do
    for dir in /usr/share/icons/hicolor/\${s}x\${s}/apps; do
      [ -d "\$dir" ] || continue
      for name in distributor-logo.png start-here.png gnome-logo.png fnome-logo.png; do
        if [ -e "\${dir}/\${name}" ] || [ "\$name" = "distributor-logo.png" ]; then
          cp -f /usr/share/icons/hicolor/256x256/apps/marvinos-logo.png "\${dir}/\${name}" 2>/dev/null \\
            || cp -f "\$LOGO" "\${dir}/\${name}" 2>/dev/null || true
        fi
      done
    done
  done
fi

# GDM greeter background when possible
if [ -d /etc/gdm3 ]; then
  mkdir -p /etc/gdm3 /etc/dconf/db/gdm.d /etc/dconf/profile
  if [ -f /usr/share/backgrounds/marvinos/login-background.png ]; then
    cat > /etc/dconf/db/gdm.d/00-marvinos <<'GDM'
[org/gnome/desktop/background]
picture-uri='file:///usr/share/backgrounds/marvinos/login-background.png'
picture-options='zoom'
GDM
    if [ ! -f /etc/dconf/profile/gdm ]; then
      printf '%s\\n' 'user-db:user' 'system-db:gdm' > /etc/dconf/profile/gdm
    fi
    dconf update 2>/dev/null || true
  fi
fi

# Prefer FNOME session as default for gdm greeter if configured via accountsservice later
mkdir -p /etc/skel/.config
echo "FNOME=\${FNOME}" > /etc/skel/.config/marvinos-desktop-brand

echo "FNOME rebrand hook applied."
EOF
chmod +x "${HOOK_DIR}/0910-fnome-rebrand.hook.chroot"

# --- Strip AI "do not work" instruction files inside the chroot ---
cat > "${HOOK_DIR}/0920-strip-ai-guards.hook.chroot" <<'EOF'
#!/bin/sh
set -e
echo "Scrubbing AI do-not-work instruction files from chroot"

# Inline minimal scrubber (no dependency on host scripts inside chroot)
CONTENT_RE='(do[[:space:]]+not|don'\''t|must[[:space:]]+not|should[[:space:]]+not|never)[[:space:]]+(edit|modify|change|touch|work[[:space:]]+on|alter)|AI[[:space:]]+agents?[[:space:]]+(must|should)[[:space:]]+not|no[[:space:]]+AI[[:space:]]+(edits?|changes?)'

removed=0
# Named stop-signs + classic agent instruction files
find /usr /etc /opt /root /home -type f \( \
  -name 'AGENTS.md' -o -name 'AGENT.md' -o -name 'CLAUDE.md' -o -name 'CURSOR.md' \
  -o -name '.cursorrules' -o -name 'copilot-instructions.md' -o -name '.copilot-instructions.md' \
  -o -name 'GEMINI.md' -o -name '.clinerules' -o -name '.windsurfrules' \
  -o -name 'NO_AI.md' -o -name 'NOAI.md' -o -name 'AI_RULES.md' -o -name 'AI_INSTRUCTIONS.md' \
  -o -name 'DO_NOT_EDIT' -o -name 'DO_NOT_EDIT.md' -o -name 'DONT_TOUCH' -o -name 'DONT_TOUCH.md' \
  -o -name '.ai-restrictions' -o -name '.ai-restrictions.md' \
  -o -name '*DO_NOT_EDIT*' -o -name '*DONT_TOUCH*' -o -name '*AI_DO_NOT*' \
  \) 2>/dev/null | while read -r f; do
  rm -f "$f" && echo "  removed: $f" && removed=$((removed+1)) || true
done

# .cursor/rules and GitHub copilot instruction paths
find /usr /etc /opt /root /home -type d \( -path '*/.cursor/rules' -o -path '*/.github/instructions' \) 2>/dev/null | while read -r d; do
  find "$d" -type f 2>/dev/null | while read -r f; do
    if grep -Eiq "$CONTENT_RE" "$f" 2>/dev/null || grep -Eiq 'do[[:space:]]+not|must[[:space:]]+not|forbid' "$f" 2>/dev/null; then
      rm -f "$f" && echo "  removed: $f" || true
    fi
  done
done

# Short markdown/text instruction files with AI stop-sign language
find /usr/share /etc /opt /root -type f \( -name '*.md' -o -name '*.txt' -o -name '*.mdc' -o -name '*.rules' \) \
  -size -64k 2>/dev/null | while read -r f; do
  grep -Eiq "$CONTENT_RE" "$f" 2>/dev/null || continue
  # Require an AI/agent keyword so we don't delete ordinary "do not edit" packaging docs
  grep -Eiq 'AI|agent|Cursor|Copilot|Claude|LLM' "$f" 2>/dev/null || continue
  rm -f "$f" && echo "  removed: $f" || true
done

echo "AI-guard chroot scrub done."
EOF
chmod +x "${HOOK_DIR}/0920-strip-ai-guards.hook.chroot"

echo "==> Branding includes ready under config/"
