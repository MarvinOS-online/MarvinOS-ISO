# MarvinOS branding artwork

## Hand-edit these

| Path | Role |
|---|---|
| [`../MarvinOS.png`](../MarvinOS.png) | **Master source** (1536×1024). Edit this, then regenerate. |
| [`generated/`](generated/) | **All derived sizes** used by the ISO rebrand. Safe to replace individual files by hand if you prefer. |

## Regenerating from the master

From the repo root (needs ImageMagick `magick`):

```bash
# logos: 16 22 24 32 48 64 96 128 256 512
# wallpapers: 1366x768, 1920x1080, 2560x1440, 3840x2160
# plus grub/isolinux/plymouth/calamares helpers
# (see archive/rebranding/scripts/generate-artwork.sh or re-run the agent recipe)
```

## What’s in `generated/`

**Icons (square crops of the master):** `logo-16.png` … `logo-512.png`  
Also: `distributor-logo.png` (= 256), `plymouth-logo.png`

**Wallpapers:** `wallpaper-{1366x768,1920x1080,2560x1440,3840x2160}.png`  
Also: `login-background.png`, `marvinos-default.png` (both = 1920×1080)

**Boot:** `grub-splash.png` (1920×1080, dimmed), `isolinux-splash.png` (640×480)

**Calamares helpers:** `calamares-product-logo-128.png`, `calamares-welcome-800x450.png`, `calamares-slide-800x480.png`, `calamares-chooser-320x200.png`

**Fallback:** `marvinos-wordmark.svg`

## Not renamed

GNOME stays GNOME (no FNOME). Branding is MarvinOS only.

## Not yet wired into the live ISO

These files live here for hand editing and for the rebrand phase of the offline/ISO plan. Active Calamares branding under `config/includes.chroot/etc/calamares/branding/marvinos/` still has older placeholders until that phase copies from `generated/`.
