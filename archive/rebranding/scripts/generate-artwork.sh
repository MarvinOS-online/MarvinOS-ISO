#!/usr/bin/env bash
# Generate MarvinOS branding assets from the root placeholder image via ImageMagick.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
source "${ROOT}/config.env"

SRC="${ROOT}/${SOURCE_ARTWORK}"
OUT="${ROOT}/artwork/generated"
IM="magick"

if [[ ! -f "${SRC}" ]]; then
  echo "error: source artwork not found: ${SRC}" >&2
  exit 1
fi

if ! command -v magick >/dev/null 2>&1; then
  if command -v convert >/dev/null 2>&1; then
    IM="convert"
  else
    echo "error: ImageMagick (magick/convert) required" >&2
    exit 1
  fi
fi

mkdir -p "${OUT}"
echo "==> Generating artwork from ${SOURCE_ARTWORK}"

# Full-scene wallpapers (cover crop to common resolutions)
make_wallpaper() {
  local w="$1" h="$2" name="$3"
  "${IM}" "${SRC}" -resize "${w}x${h}^" -gravity center -extent "${w}x${h}" \
    -strip "PNG32:${OUT}/${name}"
  echo "    ${name} (${w}x${h})"
}

make_wallpaper 1920 1080 wallpaper-1920x1080.png
make_wallpaper 2560 1440 wallpaper-2560x1440.png
make_wallpaper 3840 2160 wallpaper-3840x2160.png
make_wallpaper 1366 768  wallpaper-1366x768.png

# GRUB / isolinux splash (same treatment, slightly darker for menu readability)
"${IM}" "${SRC}" -resize '1920x1080^' -gravity center -extent 1920x1080 \
  -fill 'rgba(0,0,0,0.35)' -draw 'rectangle 0,0 1920,1080' \
  -strip "PNG32:${OUT}/grub-splash.png"
echo "    grub-splash.png"

"${IM}" "${OUT}/grub-splash.png" -resize 640x480! -strip "PNG32:${OUT}/isolinux-splash.png"
echo "    isolinux-splash.png"

# Login / lock screen background
cp -f "${OUT}/wallpaper-1920x1080.png" "${OUT}/login-background.png"
echo "    login-background.png"

# Square logo crops for icons (logo is centered in source)
make_icon() {
  local size="$1"
  "${IM}" "${SRC}" -gravity center -crop '%[fx:min(w,h)]x%[fx:min(w,h)]+0+0' +repage \
    -resize "${size}x${size}" -strip "PNG32:${OUT}/logo-${size}.png"
  echo "    logo-${size}.png"
}

for s in 512 256 128 64 48 32; do
  make_icon "${s}"
done

# Distributor logo used by some desktop environments / about dialogs
cp -f "${OUT}/logo-256.png" "${OUT}/distributor-logo.png"
echo "    distributor-logo.png"

# Plymouth boot logo (transparent-ish: soft edge on square crop)
"${IM}" "${OUT}/logo-256.png" \( +clone -alpha extract -blur 0x1 \) \
  -compose CopyOpacity -composite -strip "PNG32:${OUT}/plymouth-logo.png" || \
  cp -f "${OUT}/logo-256.png" "${OUT}/plymouth-logo.png"
echo "    plymouth-logo.png"

# XFCE / desktop default symlink target name
cp -f "${OUT}/wallpaper-1920x1080.png" "${OUT}/marvinos-default.png"

# Simple SVG wrapper referencing nothing — text badge for fallbacks
cat > "${OUT}/marvinos-wordmark.svg" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="640" height="160" viewBox="0 0 640 160">
  <rect width="640" height="160" fill="#0a1628"/>
  <text x="320" y="100" text-anchor="middle"
        font-family="DejaVu Sans, sans-serif" font-size="72" font-weight="700"
        fill="#e8f0ff">MarvinOS</text>
</svg>
EOF
echo "    marvinos-wordmark.svg"

echo "==> Artwork ready in artwork/generated/"
