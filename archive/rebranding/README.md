# Archived MarvinOS rebranding

This directory preserves the **Debian → MarvinOS / GNOME → FNOME** rebranding
pipeline that was removed from the active build. Restore pieces from here if
you want the full trademark/desktop rebrand again.

## Contents

| Path | Role |
|------|------|
| `scripts/prepare-branding.sh` | Wrote os-release, logos, FNOME sessions, hooks |
| `scripts/generate-artwork.sh` | ImageMagick variants from `MarvinOS.png` |
| `scripts/remove-ai-guards.sh` | Scrubbed AI “do not work” instruction files |
| `hooks/0900-*.hook.chroot` | Re-assert MarvinOS identity in chroot |
| `hooks/0910-*.hook.chroot` | GNOME → FNOME string/logo rebrand |
| `hooks/0920-*.hook.chroot` | AI-guard scrub inside chroot |
| `hooks/0940-*.hook.chroot` | Forced Flatpak/Flathub enablement |
| `includes-snapshot/` | Identity files, FNOME assets, wallpapers, etc. |

## How it was wired (historical)

1. `build.sh branding` ran scrub → artwork → `prepare-branding.sh` → installer prep
2. `prepare-branding.sh` populated `config/includes.chroot` and generated hooks
3. live-build copied includes + ran hooks after package install

## Restore (high level)

1. Copy archived scripts back under `scripts/`
2. Copy hooks into `config/hooks/normal/`
3. Merge `includes-snapshot/` into `config/includes.chroot/`
4. Call `prepare-branding.sh` again from `build.sh` (see git history / this README)
5. Re-enable `DESKTOP_BRAND_NAME=FNOME` and related keys in `config.env`

Active builds after archival: stock GNOME naming, FitLab preinstalled,
Calamares asks about firmware / Flathub / Snap; LUKS + Btrfs remain defaults.
