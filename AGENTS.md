# Notes for coding agents (MarvinOS live ISO installer)

## Product organization (two repos + umbrella)

This tree is the **ISO installer** only (GitHub: [MarvinOS-online/MarvinOS-ISO](https://github.com/MarvinOS-online/MarvinOS-ISO)). MarvinOS is **not** a monorepo.

| Layer | Repo | Local path |
|---|---|---|
| Umbrella (map + pin matrix) | [MarvinOS-online/MarvinOS](https://github.com/MarvinOS-online/MarvinOS) | `../MarvinOS-umbrella` |
| AIFS (app + `.deb` + apt) | [MarvinOS-online/MarvinOS-AIFS](https://github.com/MarvinOS-online/MarvinOS-AIFS) | `../fitlab-core-main` |
| **This repo (ISO)** | [MarvinOS-online/MarvinOS-ISO](https://github.com/MarvinOS-online/MarvinOS-ISO) | `.` / `MarvinOS` |

**Ownership**

1. **AIFS ships** the `.deb` (Release + Pages apt). ISO agents must **not** edit AIFS sources or rebuild/replace the `.deb` unless the user asks.
2. **ISO pins and stages** — set `MARVINOS_AIFS_RELEASE_TAG` in `config.env` to a known-good tag; restage offline plant when the consume contract changes.
3. After any AIFS contract change you depend on, bump the pin **and** update umbrella [RELEASES.md](https://github.com/MarvinOS-online/MarvinOS/blob/main/RELEASES.md).
4. **Apt upgrades stay on AIFS Pages** (`https://marvinos-online.github.io/MarvinOS-AIFS/`). This ISO repo does not host the updater. First-install uses the pinned `.deb` in the squashfs.

Offline plant (`vendor/offline/`, `config/includes.binary/marvinos-offline/`) is **gitignored** (~17 GB). Never commit it. Stage with `MARVINOS_OFFLINE_FORCE=1` when schema bumps (see umbrella `ollama-full-runtime-1`).

## NVIDIA open-driver plant (2026-12-18)

`nvidia/debs/` must contain the NVIDIA `nvidia-open` closure, including
`nvidia-kernel-open-dkms`, `firmware-nvidia-gsp` (or `nvidia-firmware`),
`nvidia-installer-cleanup` or `nvidia-kernel-support`, and `libcuda1` or
`libnvidia-compute`. The previous 15-deb plant is incomplete. `prepare-installer.sh`
refreshes just that directory when the rest of the bundle is already complete.
Pascal build hosts pin the CUDA driver repo at `-1`; staging disables apt
preferences while downloading. A GPU host must not finish auto-setup as a thin
client when `nvidia-smi` is dead.

**Secure Boot / MOK (hard requirement):** after the NVIDIA driver is installed,
a Secure Boot host must enroll the DKMS key on the next reboot. The MokManager
password is always **`MarvinOS`**. That password **must be visible on the
installer console/Plymouth during installation**, before the reboot into the
blue MokManager screen. Do not hide it in a root-only file, do not generate a
random password, and do not reboot so quickly that the password cannot be read.
Show: `MokManager password: MarvinOS` and the Enroll MOK steps. If a MOK
password must be shown, auto-setup clears the setup log, uses an 80-column
text screen, and does **not** reboot until the user presses Enter after seeing
that password. If Secure Boot is off, or no MOK enrollment is required, reboot
without user interaction.

The next ISO also needs the AIFS `.deb` that contains the matching driver/setup
guards. Local build: `../fitlab-core-main/dist/marvinos-desktop_2026.12.18.1821_amd64.deb`.
That package is not published yet; `prepare-installer.sh` will pick the newest
sibling `dist/` `.deb` when it is present.

## Offline docs — read before changing installer guts

Vendor docs live under [`docs/`](docs/README.md) (Calamares deploy/LUKS/initramfs
samples + QEMU QMP). **Before** editing Calamares modules, shellprocess hooks,
initramfs/LUKS behavior, or QMP automation, open the matching files there first.

Especially: `docs/calamares/modules/initramfs.conf` and
`docs/calamares/docs-deploy-luks.txt` document the Debian live-build footgun
(`live-*` diverting `update-initramfs`) that caused empty cryptroot / BusyBox.

This tree builds a **Debian Trixie live ISO** (GNOME + Calamares) that preinstalls
the **MarvinOS AIFS** desktop/stack package (`marvinos-desktop`).

**Public ISO download:** first stable release. BitTorrent from johnvm — magnet,
`.torrent`, and SHA256 in [`docs/DOWNLOAD.md`](docs/DOWNLOAD.md) /
[`README.md`](README.md). The same image is also on the GitHub stable release
as parts under 2 GiB:
https://github.com/MarvinOS-online/MarvinOS-ISO/releases/tag/stable
After a successful ISO build and after every push to `main`/`master`, re-seed
with `./scripts/publish-iso-torrent-share.sh` (skill
`.cursor/skills/marvinos-torrent-iso-publish/`).

## Where to get the Debian package

**Current installer package:** `marvinos-desktop_2026.12.18.1510` (`v2026.12.18.1510`).
Stage this Release for the next ISO. `config.env` `MARVINOS_AIFS_RELEASE_TAG`
must stay on that tag until a newer AIFS package is published for the installer.

The `.deb` is **not** stored in the AIFS git tree (`dist/` is gitignored). Get it from **GitHub Releases**:

- Repo: https://github.com/MarvinOS-online/MarvinOS-AIFS  
- Current release tag: `v2026.12.18.1510`  
- Asset name: `marvinos-desktop_2026.12.18.1510_amd64.deb`  
- Direct asset URL:

```text
https://github.com/MarvinOS-online/MarvinOS-AIFS/releases/download/v2026.12.18.1510/marvinos-desktop_2026.12.18.1510_amd64.deb
```

```bash
curl -fsSL -o vendor/marvinos-desktop.deb \
  https://github.com/MarvinOS-online/MarvinOS-AIFS/releases/download/v2026.12.18.1510/marvinos-desktop_2026.12.18.1510_amd64.deb
```

Or “latest” (filename still includes the version in the asset name — prefer listing the release API or a pinned tag):

```bash
gh release download -R MarvinOS-online/MarvinOS-AIFS -p 'marvinos-desktop_*_amd64.deb' -D vendor/
mv vendor/marvinos-desktop_*_amd64.deb vendor/marvinos-desktop.deb
```

### `prepare-installer.sh` resolution order

1. Newest `../fitlab-core-main/dist/marvinos-desktop_*_amd64.deb`
2. Else existing `vendor/marvinos-desktop.deb`
3. Else GitHub Release via `gh` (`MARVINOS_AIFS_RELEASE_TAG`, default `latest`) or `MARVINOS_AIFS_DEB_URL`

Env knobs (also commented in `config.env`):

- `MARVINOS_AIFS_RELEASE_TAG=v2026.12.18.1510` (or `latest`)
- `MARVINOS_AIFS_DEB_URL=...` override

## What “install” means (two layers)

### 1) Calamares / Debian install (`calamares-install-marvinos`)

Live desktop launcher: **Install MarvinOS**. Wrapper:
`config/includes.chroot/usr/bin/calamares-install-marvinos`.

This installs Debian (Trixie) + GNOME with LUKS+Btrfs defaults (plain EFI +
`/boot`, LUKS on `/` only — Clevis/Tang-ready) and already includes the
preinstalled `marvinos-desktop` package from the squashfs. Nouveau is
blacklisted from first boot (`marvinos-blacklist-nouveau.conf` + live cmdline).

It does **not** finish bringing up Ollama/Qdrant/indexers.

User-facing reminders live in:

- Calamares slideshow: `config/includes.chroot/etc/calamares/branding/marvinos/show.qml`
- Desktop note: `config/includes.chroot/etc/skel/Desktop/Finish-MarvinOS-Setup.txt`
- Extras page copy: `packagechooser.conf` / `packagechooserq.qml`

### Install profile + Extras (Calamares)

Live ISO always boots a full GNOME desktop for Calamares. The **installed**
system profile is chosen on Extras:

| Extras id | Default | Effect |
|---|---|---|
| `full-desktop` | on (UI only) | Default graphical profile; not planted as an id — absence of `headless` means desktop |
| `headless` | off | Purge GNOME/GDM on target; `multi-user.target`; force OpenSSH + fail2ban; skip Flatpak/Snap / Accessories |
| `ssh` | off | Desktop: install/enable OpenSSH **and** fail2ban when checked; disable/purge both when unchecked. Headless always forces SSH + fail2ban |
| `luks-wipe` | **follows Encrypt** | Random wipe before LUKS (slow). Default **on** when Partitions Encrypt is selected, **off** when not; user can still toggle. Long security warning when on |
| `passwordless-sudo` | off | NOPASSWD sudoers (security warning in UI) |
| *(always-on desktop)* | — | Non-free firmware; Flatpak+Flathub; Snap; GNOME Accessories; Chromium (no Debian homepage/bookmarks) |
| *(always-on all profiles)* | — | **zram-tools** + enabled `zramswap.service` (compressed RAM swap; `/etc/default/zramswap`) |

Implementation:

- Default desktop package set: `config/package-lists/marvinos-desktop.list.chroot`
- Base always-on packages (incl. `zram-tools`): `scripts/configure-live-build.sh` → `marvinos-base.list.chroot`
- Profile script: `marvinos-apply-install-profile` (before DM; writes
  `/var/lib/marvinos/install-profile`)
- DM substitute: `marvinos-displaymanager` (no-op when headless)
- Accessories / Flathub / Snap: `marvinos-apply-extras`
- Marker: `install-profile=desktop|headless`; headless also touches `headless`
- **Shellprocess footguns:**
  1. **Calamares 3.3 `instances:` requirement:** every `shellprocess@<id>` in `settings.conf` `sequence:` MUST have a matching entry in `instances:` (`id`, `module: shellprocess`, `config: shellprocess_<id>.conf`) — without it, Calamares silently skips ALL `shellprocess@*` jobs!
  2. **${gs[…]} undefined → install error, not skip:** shellprocess aborts the whole job with “variables that are not defined”. Booleans in GS are **not** expanded (only strings/ints). Never `${gs[reuseRootPassword]}`. For Extras, **empty** `packageChoice` **removes** `packagechooser_packagechooserq` from GS — `packagechooserq.qml` must always pass a non-empty string (e.g. `full-desktop` when no optional ids). Keep GS expansion in `shellprocess@marvinos-plant-extras-ids-from-gs`, with always-run `marvinos-plant-extras-ids` / `marvinos-apply-install-profile` / `marvinos-displaymanager` / `marvinos-apply-extras` behind it. Never `${ROOT}` on a must-run line (same failure mode).
  3. **Headless purge safety:** `marvinos-desktop` depends on `wireplumber` + `gir1.2-gtk-4.0`/`adw-1` (`adwaita-icon-theme`, `at-spi2-core`), so `HEADLESS_PURGE_PKGS` must purge only display/session/shell/GUI-app packages (`gdm3`, `gnome-shell`, `gnome-session*`, `nautilus`, `xwayland`, etc.) and filter to installed packages only.
  4. **`LD_PRELOAD` show-password helper (`libmarvinos-showpw.so`):** `scripts/marvinos-showpw.cpp` MUST strip itself from `LD_PRELOAD` in its constructor so Calamares child processes (`chroot`, `dpkg`, `apt-get`, `shellprocess`) never inherit it; otherwise `remove-live` purging `calamares`/`libqt6widgets6` crashes every subsequent `chroot` command with exit 127 (`missing libQt6Widgets.so.6`).
  5. **Installer leftovers on installed system:** `shellprocess@marvinos-purge-installer` must be **dontChroot:true** (host discovers `calamares-root-*`). With dontChroot:false, live `/proc/cmdline` still has `boot=live` and `marvinos-remove-live-installer` used to refuse `ROOT=/`, skipping the purge — **Install MarvinOS / calamares stayed on disk**. Finish-MarvinOS-Setup is intentional until setup-completed (then no-op); do not confuse it with Calamares.
- **Package lists:** `scripts/configure-live-build.sh` **rewrites** `marvinos-base.list.chroot` and `marvinos-desktop.list.chroot` on every configure — edit that script (not only the list files) when adding base or desktop packages.

**E2E desktop:** check Extras → **OpenSSH server (+ fail2ban)** so
`e2e-verify-guest.sh` can SSH in (SSH is off by default on desktop).

**Headless firstboot:** `marvinos-setup-firstboot.service` is
`WantedBy=multi-user.target` (and graphical); auto-setup runs without GDM.
Finish-setup desktop UX is N/A on headless — use console/SSH + logs.

### 2) Stack configure (`marvinos-setup`) — after first boot

**Default on installed systems:** `marvinos-setup-firstboot.service` runs
`/usr/sbin/marvinos-auto-setup` before GDM when present
(`Before=display-manager.service`; also via `multi-user.target` for headless).
Vocabulary after Calamares:

| Step | What happens |
|---|---|
| **Installer boot** | Live ISO / Calamares → disk |
| **First reboot** | Installed system: unattended `marvinos-setup` installs NVIDIA/CUDA driver if needed, then reboots (still holds login) |
| **Second reboot** | Continues setup (stack + **model downloads**); splash says this is the second reboot; then reboots again |
| **Third reboot** | `setup-completed` → login screen |

Do **not** run full `marvinos-setup` inside Calamares exec — the driver install
needs a real boot of the target kernel and the exit-10 reboot loop.

Manual / repair:

```bash
sudo marvinos-setup
# thin client:
sudo MARVINOS_MODE=thin marvinos-setup
# no usable NVIDIA / skip driver changes:
sudo MARVINOS_FORCE_DEVICE=cpu marvinos-setup
```

Opt out of auto-setup: `touch /var/lib/marvinos/skip-auto-setup` or cmdline
`marvinos.skip_auto_setup=1`. Log: `/var/log/marvinos-auto-setup.log`.

**Full / provider baseline** (AIFS policy): NVIDIA **≥12 GiB** total VRAM, **≥6 CPU cores** recommended. Setup auto-picks full vs thin from CUDA + VRAM (≥12000 MiB ⇒ full).

**NVIDIA / CUDA warning:** `marvinos-setup` may install or replace the host NVIDIA
driver (proprietary R570–R580 for Maxwell/Pascal/Volta, or `nvidia-open` via the
CUDA apt repo for newer GPUs). It snapshots the previous driver under
`/var/lib/marvinos/nvidia-driver-backup/` first. Uninstall / purge of
`marvinos-desktop` best-effort restores it (`sudo marvinos-restore-nvidia-driver`
while the package is still installed). Reboot after any driver change.

### Package-only install (without the ISO)

```bash
sudo apt install ./marvinos-desktop_VERSION_amd64.deb   # NOT bare dpkg -i
sudo marvinos-setup
```

## ISO build pipeline (this repo)

```bash
./build.sh prepare     # stage deb into chroot + install hook
./build.sh configure   # live-build config
./build.sh iso         # sudo lb build → out/*.iso
```

**After any installer/ISO change, always clean-rebuild the ISO** (`./build.sh clean && ./build.sh iso`) before stopping — do not leave rebuilds for the user to remember.

**After every successful ISO build**, copy the image to the Proxmox store (also done by `build.sh iso`):

```bash
scp out/MarvinOS-*.iso root@10.9.0.54:/var/lib/vz/template/iso/
```

Override or disable with `MARVINOS_ISO_SCP_TARGET` (empty = skip).

Live chroot hook `0930-install-fitlab.hook.chroot` (generated by prepare) runs
`apt-get install` on the staged `.deb` so the **live** and **installed** systems
include the package. Calamares `marvinos-extras` only configures optional
Flathub/Snap/firmware choices — it does **not** run `marvinos-setup`.

## First-boot finish setup (installed)

- Systemd oneshot: `marvinos-setup-firstboot.service` → `/usr/sbin/marvinos-auto-setup`
  (holds GDM through first+second reboot; login on third reboot)
- Desktop launcher: `Finish MarvinOS Setup` → `marvinos-finish-setup` (manual repair)
- Autostart prompt: `etc/xdg/autostart/marvinos-finish-setup.desktop` (`--prompt`, skips live; no-op if setup-completed)

## Remaining notes for the next agent

1. After changing the AIFS package, bump the ISO’s staged deb and record the version in `out/build-timing.log` / ISO filename metadata.
2. Optional: Calamares post-install job that drops Install MarvinOS from the target desktop (live-only launcher).
3. `FITLAB_*` env aliases remain for compatibility; prefer `MARVINOS_DESKTOP_DEB` / `MARVINOS_AIFS_*`.
4. **Apt update repo is live** — Pages apt enabled in ISO hooks (2026-12-12);
   see handoff below.

## Reply from AIFS agent (2026-12-12) — apt update repo live

The signed apt repo on GitHub Pages is **published and working**. Installed
systems keep `/etc/apt/sources.list.d/marvinos-aifs.list` so they can
`apt upgrade marvinos-desktop` after first boot.

### What to pin / stage

- Current Release: `v2026.12.18.1510`
- Asset: `marvinos-desktop_2026.12.18.1510_amd64.deb`
- URL:
  `https://github.com/MarvinOS-online/MarvinOS-AIFS/releases/download/v2026.12.18.1510/marvinos-desktop_2026.12.18.1510_amd64.deb`
- `MARVINOS_AIFS_RELEASE_TAG` in `config.env` → `v2026.12.18.1510` (still prefer
  newest local `../fitlab-core-main/dist/` when present).
- Apt seeding itself landed in `2026.12.12.1114`; that older tag is history, not
  the package to stage now.

### Apt repo (ongoing upgrades — not the ISO pin)

| Item | Value |
|---|---|
| Base URL | `https://marvinos-online.github.io/MarvinOS-AIFS/` |
| Suite / component | `stable` / `main` |
| sources line | `deb [signed-by=/usr/share/keyrings/marvinos-aifs.gpg] https://marvinos-online.github.io/MarvinOS-AIFS stable main` |
| Keyring path | `/usr/share/keyrings/marvinos-aifs.gpg` (shipped by the `.deb`) |
| Pubkey URL | `https://marvinos-online.github.io/MarvinOS-AIFS/marvinos-aifs.gpg` |

`marvinos-desktop` ≥ **2026.12.12.1114** already seeds the keyring + list +
unattended-upgrades snippet. **Keep preinstalling from the staged Release
`.deb`** in the squashfs (reproducible pin). Do **not** switch the ISO hook to
`apt install marvinos-desktop` from Pages for the initial plant — Pages is for
post-install upgrades.

### ISO build status (done 2026-12-12)

Chroot hooks **no longer disable** `marvinos-aifs.list` (`prepare-installer.sh`
0930 + `0931-offline-setup-tweaks`). Preflight before rebuild:

```bash
curl -fsSIL https://marvinos-online.github.io/MarvinOS-AIFS/dists/stable/Release | head -n 5
```

If that fails, do **not** rebuild with the list enabled (live-build `apt-get
update` will abort).

### After Calamares install (sanity)

```bash
test -f /etc/apt/sources.list.d/marvinos-aifs.list
test -f /usr/share/keyrings/marvinos-aifs.gpg
apt-cache policy marvinos-desktop   # should list the Pages origin
```

## Reply from AIFS agent (2026-12-12) — grant-desktop-on-login same-file install

**Cause:** `install-systemd.sh` always `install`’d `grant-desktop-on-login.sh`
onto `/opt/marvinos/...` even when `STACK_ROOT` was already `/opt/marvinos`,
so coreutils failed (“are the same file”) and `marvinos-setup` exited **1** on
second reboot.

**Fixed in AIFS** (`install` only when src≠dst; else `chmod`). New package:
`../fitlab-core-main/dist/marvinos-desktop_2026.12.12.0112_amd64.deb` — restage
and clean-rebuild the ISO before the next e2e.

## Reply from AIFS agent (2026-12-11) — exit-10 first-boot stall

**Cause was in AIFS, not the ISO wrapper logic you suspected as primary.**

`fitlab-core-main` `setup-native.sh` `run_driver_check()` was swallowing
`ensure-nvidia-driver.sh`’s exit **10** and returning **0** after printing
“REBOOT REQUIRED / Or: sudo marvinos-setup -y -r”. That matches the truncated
detail-log line and the “holding login / first-reboot” loop: auto-setup never
got exit 10, and if `nvidia-smi` briefly looked OK it skipped
`schedule_reboot`.

**Fixed in AIFS:** that path now **`exit 10`** and emits `MARVINOS_REBOOT_REQUIRED=1`.
Your ISO change (honor exit 10 even when `nvidia_ok`) remains correct defense
in depth.

**ISO next step:** restage a new `marvinos-desktop` `.deb` from
`../fitlab-core-main/dist/` (or a published Release once committed) and
clean-rebuild the ISO before the next VM e2e. Keep treating exit **10** as
reboot-required.

## ISO wrapper note (2026-12-11) — TERM after exit-10 left stale first-reboot

Even with AIFS exit **10** fixed, e2e still stuck on first reboot: log showed
`MARVINOS_REBOOT_REQUIRED=1` then immediately `received TERM during auto-setup`,
**no** `marvinos-setup exit=` line and **no** `schedule_reboot`. `on_signal`
only advanced phase when `! nvidia_ok`, but after the `.run`/DKMS install
`nvidia-smi` already looked OK — phase stayed `first-reboot` while
`marvinos-wait-for-setup` held login forever on the stale phase file.

**ISO fixes** (this tree): `on_signal` treats NVIDIA + `first-reboot` as
reboot-required regardless of `nvidia-smi`; `allow_nvidia_modules` runs
`update-initramfs -u` in the background; wait-for-setup releases login if
firstboot is inactive with a stale phase for >90s (raised to **900s** in
ISO `20261212-033118` — 90s released GDM mid-DKMS).

## e2e notes (2026-12-11) — ISO 033118 retest

Three-reboot path **worked** (`setup-completed` present; second reboot
models/stack ran).

1. **Keyboard `XKBLAYOUT=cn`** — automation click/typing bug on the Calamares
   Keyboard page (also hit Serbian/Hebrew the same way). **Do not** pin the
   product to English US; next e2e must use a different Keyboard path (no
   filter-typing into the wrong pane; prefer title-bar → Alt+N when already US,
   or Tab/arrows instead of abs-click + type).
2. **`/home/<user>` “empty” was a false alarm** — host probe mounted only
   `subvol=@`, so `@/home` looked empty while the real home lived on
   `subvol=@home` (`fstab` `subvol=/@home`). Disk check: `@home/marvin` already
   had skel from install (`usersq` after `mount`). Classic web reports
   (Pop!_OS manual `@`/`@home`, EOS/Calamares) are the same overlay trap —
   useradd into `@` when `@home` is not mounted — but our Calamares order is
   `mount` → … → `usersq`, and `@home` was populated correctly. Login rejects
   were the cn layout, not a missing home.


## e2e notes (2026-12-12) — ISO 045810 + deb 2026.12.11.2342

Clean-rebuild ISO `MarvinOS-0.1-trixie-amd64-20261212-045810.iso` with
`marvinos-desktop` **2026.12.11.2342**. Calamares install + LUKS OK.

**Second-reboot stall:** `marvinos-setup` exited **1** with
`install: .../grant-desktop-on-login.sh ... are the same file` (AIFS bug —
noted in `fitlab-core-main/AGENTS.md`). Auto-setup left `phase=second-reboot`
without `setup-completed`; wait-for-setup held GDM. For this test host,
`setup-completed` was touched so login is available; `needs-setup` remains
for Finish Setup / a fixed `.deb`.

**License automation:** accept checkbox via title-bar → Tab → Space (red
outline clicks often miss). Norwegian UI when Welcome language flips.

**Keyboard:** still do not filter-type layouts; Alt+N when already US.


## e2e notes (2026-12-12) — ISO 062726 + deb 2026.12.12.0112

Restaged fixed AIFS package; clean-rebuild
`MarvinOS-0.1-trixie-amd64-20261212-062726.iso`. Three-reboot path completed
(`models ready — third reboot`); GDM login available. grant-desktop same-file
failure is gone.

## Offline Ollama plant (2026-12-12)

062726 e2e still `ollama pull`’d qwen2.5:1.5b / 7b / qwen3-vl:4b — no
`offline-bundle-installed` marker; Calamares `find_bundle` missed the live
medium. Fix: harden `marvinos-install-offline-bundle` (sr0 mount, fail live
install if plant misses, mirror to `DATA_ROOT`, ollama:ollama 755/644);
`marvinos-auto-setup` calls plant before setup; AIFS `setup-native.sh` moves
from `DATA_ROOT` / plant before pulls. Deb **2026.12.12.1027** + new ISO.

## Post-install health checks (required after a successful install / e2e)

Run these **after** the three-reboot path reaches login (GDM or desktop).
Do **not** call the install “green” until this checklist passes.
Prefer SSH into the guest when possible; console/QMP is fine for LUKS unlock
only. Discover the guest IP from ARP/MAC if the documented address moved
(DHCP) — e.g. VM100 MAC `bc:24:11:82:ea:e1` may not stay on a fixed `.150`.

### Preconditions

1. LUKS unlocked (passphrase = install user password in e2e, unless noted).
2. Logged-in desktop **or** SSH as the installed user (e.g. `marvin`).
3. For offline e2e: guest egress may be blocked — health checks below are
   **local-only** (no requirement to reach the internet).
4. If SSH password fails but LUKS works, fall back to RO disk inspect on a
   **stopped** VM (never leave host maps open while the VM is running).

### A — Markers (must all be true)

```bash
test -f /var/lib/marvinos/setup-completed
test ! -e /var/lib/marvinos/needs-setup   # or empty/absent
# phase should be third-reboot or file may remain after success:
cat /var/lib/marvinos/auto-setup.phase 2>/dev/null || true
test -f /var/lib/marvinos/offline-bundle-installed
cat /var/lib/marvinos/offline-bundle-installed
# expect components mentioning: ollama-models qdrant pip-wheels vision whisper
# (and ollama-bin / nvidia / piper / licenses as staged)
cat /var/lib/marvinos/install-profile   # desktop | headless
```

### B — Package + mode

```bash
dpkg-query -W -f='${Package} ${Version}\n' marvinos-desktop
# pin must be ≥ the deb restaged into this ISO (see latest AIFS reply in this file)
grep -E '^MARVINOS_MODE=' /etc/marvinos/system.env
# full provider: MARVINOS_MODE=full (thin only when intentionally thin)
# Profile / SSH (desktop e2e must have checked Extras ssh):
systemctl get-default   # graphical.target (desktop) or multi-user.target (headless)
systemctl is-enabled ssh fail2ban
# headless: no gnome-shell / gdm3; desktop: gnome-shell installed; accessories only if Extras id set
dpkg-query -W gnome-shell gdm3 2>/dev/null || true
```

### C — systemd stack

```bash
systemctl is-active marvinos.target          # expect: active
systemctl is-active marvinos-file-api \
  marvinos-qdrant marvinos-peer-gateway marvinos-web \
  marvinos-whisper marvinos-tts ollama       # all active on full node
# optional extras when present:
systemctl is-active marvinos-indexer marvinos-rag-indexer \
  marvinos-vision-indexer marvinos-ranker marvinos-context-builder \
  marvinos-desktop-agent marvinos-fleet-sync 2>/dev/null || true
systemctl --failed 'marvinos*' 'ollama*'     # expect: none failed
```

### D — API / backends

```bash
curl -sS --max-time 5 --unix-socket /run/marvinos/file-api.sock \
  http://localhost/health
# expect JSON: status=ok, ollama=true, qdrant=true, qdrant_state=ready

curl -sS --max-time 5 http://127.0.0.1:11434/api/tags | head -c 400
# expect the staged models present, e.g.:
#   qwen2.5:1.5b  qwen2.5:7b  qwen3-embedding:0.6b  qwen3-vl:4b
# (names may appear under library/ manifests; tags API lists :tags)

# models on disk (offline plant) — should be large, ollama-owned:
du -sh /var/lib/marvinos/ollama/models
# expect ~9G when full offline plant was used
namei -l /var/lib/marvinos/ollama/models | head
```

### E — GPU (full / provider)

```bash
nvidia-smi -L
# expect at least one NVIDIA GPU; Whisper device should be cuda when GPU present:
grep -E '^MARVINOS_WHISPER_DEVICE=' /etc/marvinos/system.env
```

### F — UX / install leftovers (desktop session)

```bash
# Installer must NOT remain on the installed system:
test ! -e /usr/share/applications/calamares-install-marvinos.desktop
test ! -e "$HOME/Desktop/calamares"* 2>/dev/null || true
# Finish-setup launcher may remain until setup-completed (then no-op/prompt skip)
ls "$HOME/Desktop"/Finish-MarvinOS-Setup.txt 2>/dev/null || true
```

### G — Auto-setup log sanity (if anything looks wrong)

```bash
grep -E 'exit=|FAIL|ERROR|install-systemd complete|setup OK|Qdrant' \
  /var/log/marvinos-auto-setup.log | tail -40
# success signature: marvinos-setup exit=0 and "third reboot" / setup-completed
# known-bad signature: exit=2 right after "Installing Qdrant from offline plant"
#   without "install-systemd complete" → restage AIFS ≥ 2026.12.12.2044
```

### H — No Debian logos / branding (live + installed)

```bash
# Vendor logos must be MarvinOS (not debian-logos swirl / "debian 13")
readlink -f /etc/alternatives/vendor-logos
# expect: .../marvinos-logos
readlink -f /etc/alternatives/desktop-login-background
# expect: .../marvinos/login-background.svg (or other marvinos path)
# Active assets must not embed Debian wordmark:
strings /usr/share/images/vendor-logos/logo-text-version-64.png | grep -i debian || echo OK
strings "$(readlink -f /etc/alternatives/desktop-login-background)" | grep -iE 'debian[[:space:]]*13|debian' || echo OK
# GDM
grep '^logo=' /etc/gdm3/greeter.dconf-defaults
grep -r picture-uri /etc/dconf/db/gdm.d/ 2>/dev/null
# expect vendor-logos path + marvinos wallpaper — not ceratopsian "debian 13"
# GNOME Background picker: only MarvinOS (no debian-*/adwaita/amber/blobs)
ls /usr/share/gnome-background-properties/
# expect: marvinos.xml only
ls /usr/share/backgrounds/
# expect: marvinos/ only
```

### Pass / fail for agents

| Result | Action |
|---|---|
| **All of A–E pass** (F–H as applicable) | Install/e2e may be marked successful; play Mr. Roboto only when the plan says so |
| Markers missing / `needs-setup` present / `marvinos-setup exit≠0` | **Fail** — do not claim success; diagnose logs; do not fake `setup-completed` |
| Debian swirl / “debian 13” still on GDM/login/wallpaper/vendor-logos | **Fail** — branding not done; fix hook/includes before claiming green |
| SSH unreachable but console at GDM | Unlock LUKS; re-check IP; only then RO-mount a **stopped** disk if SSH still broken |
| Offline e2e | Same checklist; do not require Flathub/Snap/Pages/network pulls |

Wire the same asserts into `scripts/e2e-verify-guest.sh` / `e2e-run-and-report.sh` when changing verification — keep this section and the script in sync.

## Ownership

See **Product organization** at the top of this file and the umbrella
[AGENTS.md](https://github.com/MarvinOS-online/MarvinOS/blob/main/AGENTS.md) /
[RELEASES.md](https://github.com/MarvinOS-online/MarvinOS/blob/main/RELEASES.md).

- Application / `.deb`: `fitlab-core-main` / [MarvinOS-AIFS](https://github.com/MarvinOS-online/MarvinOS-AIFS) — **source of truth only**.
  Agents in this repo must **never** edit that tree or rebuild/replace the
  `marvinos-desktop` `.deb`. If the package needs a change, ask the user.
- Distro ISO / Calamares: **this** [MarvinOS-ISO](https://github.com/MarvinOS-online/MarvinOS-ISO) tree (overlays,
  hooks, offline ISO bundle, Calamares — not AIFS sources).
- Pin bumps: keep `config.env` `MARVINOS_AIFS_RELEASE_TAG` aligned with umbrella
  RELEASES.md whenever a new known-good AIFS contract ships.

## Offline plant miss (2026-12-12) — Calamares silent skip of `${ROOT}`

**Cause:** `shellprocess_marvinos-offline-bundle.conf` invoked
`marvinos-install-offline-bundle ${ROOT}`. When Calamares leaves `ROOT`
undefined, it **silently skips** the command (same footgun documented on
`shellprocess_marvinos-apply-extras`). Install still finished; no
`offline-bundle-installed`; first-boot plant also missed once `ide2` was
emptied.

**Fix:** command is now `/bin/bash /usr/sbin/marvinos-install-offline-bundle`
with no `${ROOT}`; script discovers `calamares-root-*` like the other
marvinos-* hooks. Job moved late (after rebuild-initramfs, before
sources-media-unmount). Keep installer ISO attached through auto-setup as
a fallback.

## Licensing — AGPLv3 + AS-IS (one accept) (2026-12-13)

MarvinOS (ISO + AIFS package) distributes under **AGPLv3**. Support may be
sold; unpaid commercial use is allowed.

**Installer (this tree) must:**

1. Show **AGPLv3** full text on the Calamares license page.
2. Show a separate **AS-IS** notice (no warranty; liability limit; software
   *and* hardware damage risk — NVIDIA/driver replace, LUKS, data loss).
3. Show required **NVIDIA Driver** and **CUDA/cuDNN** EULA texts when those
   components are shipped.
4. Use stock Calamares **one global accept checkbox** covering all listed
   entries — **not** per-license checkboxes. Box starts **unchecked**; **Next
   disabled** until it is checked.

**Texts:** prefer AIFS-shipped `LICENSE` (AGPLv3) + AS-IS/`NOTICE`; stage copies
under `config/includes.chroot/usr/share/calamares/` as needed and point
`license.conf` `url: file:///…` entries at them with `required: true`.

**E2E:** title-bar → Tab → Space the **one** accept box before Alt+N. Same
policy in `../fitlab-core-main/AGENTS.md`.

## Future — root btrfs snapshots + paired `/boot` archive

**Deferred.** Canonical plan:
`../fitlab-core-main/docs/plans/snapshot-implementation.md`
(“snapshot implementation”). **Do not implement now.**

**Before that work:** installer up to speed; a remote MarvinOS peer with correct
LUKS+btrfs layout; local host may need reinstall via that installer.

Files-app (AIFS) owns scheduling/restore UI later. This ISO tree keeps current
layout and later supplies **rescue** docs/helpers. Do **not** change partition
defaults or ship snapshot tooling until AIFS asks. Summary below; full detail
in the plan doc.

### Layout (unchanged installer defaults)

| Mount | FS | Notes |
|---|---|---|
| `/boot/efi` | FAT32 ESP | Not snapshotable FS; **v1 archives ESP** onto btrfs with `/boot` |
| `/boot` | plain **ext4** (~1 GiB) | Kernels/initrd/grub.cfg; outside LUKS on purpose |
| `/` | **btrfs** on LUKS | Whole OS root snapshotted (no separate data partitions by default) |

### Snapshot contract (AIFS implements later) — v1 decisions

1. **Archive first:** compressed archives of ext4 `/boot` **and** ESP → onto
   btrfs (paths TBD with AIFS).
2. **Then snapshot** the entire btrfs root (whole OS). Thin clients included
   when installed with this layout.
3. **At rest:** local data on `/` is LUKS-encrypted by default. **Off-host (v1):**
   send full + incremental **only to another MarvinOS peer that has LUKS**;
   UI picks the peer (no free-form SCP / other-disk in v1). Transport details
   are AIFS/implementer-owned (peer channel + secrets).
4. **Space:** user max snapshot budget; **default 25%** of volume/usable space.
5. **Checksums** on archives and send payloads; verify on restore/send.
6. **Incremental restore (root send chain):** only when **full + ordered
   incrementals** are present; else re-base with a new full. UI enforces
   complete chains.
7. **Incremental mechanics (decided):** `/boot` + ESP = **full archive every
   time** (small; no deltas). Root off-host to a LUKS peer = `btrfs send` full
   + `send -p` incrementals. Local create = normal btrfs subvolume snapshot.
8. **Non-btrfs root:** AIFS grays out Snapshots (detect FS); no hard error.
9. **UI:** single **Snapshots** header button (~960×640); **Connection…** →
   **GPU / Peers…**. ISO rescue stays local LUKS + media.

### Rescue outline (ISO agent — document / live-media helper later)

When the installed system will not boot, from MarvinOS install/live media:

1. Unlock the LUKS root (`cryptsetup luksOpen …`).
2. Mount the btrfs volume; identify default/`@` and snapshot subvolumes.
3. Restore the chosen snapshot to be the bootable root (set default subvolume
   or replace `@` per the AIFS restore procedure).
4. Mount ext4 `/boot`; extract the **matching** compressed `/boot` archive.
5. Mount ESP; extract the **matching** ESP archive onto `/boot/efi`.
6. Refresh GRUB/EFI only if the procedure says so; reboot (LUKS / Clevis/Tang).

Keep install DVD/USB aligned with offline plant — rescue uses the same class of
image. Full scripts when AIFS ships Files snapshots; this section is the plan.

## Reply from AIFS agent (2026-12-13) — setup exit=2 after Qdrant (offline)

**Root cause:** not LUKS. Right after `Installing Qdrant from offline plant`,
`install-systemd.sh` ran an unguarded:

```bash
_host_ip="$(ip route get 1.1.1.1 2>/dev/null | awk '...')"
```

Offline / no usable route → `ip route get` returns **exit 2** (ENETUNREACH).
With `set -euo pipefail` that aborted before TLS / `install-systemd complete`.

**Fixed in AIFS** — restage:

- Package: `../fitlab-core-main/dist/marvinos-desktop_2026.12.12.2044_amd64.deb`
- Host IP lookup guarded with `|| true` (`install-systemd.sh`, `setup-native.sh`)
- LUKS: setup uses soft `--detect` by default; `--strict`/exit 2 only if
  `MARVINOS_LUKS_STRICT=1`
- Offline pip: after `--no-index` fails → `--retries 0 --timeout 5` (no retry
  storm); `MARVINOS_PIP_OFFLINE=1` skips network

ISO still owns planting `setuptools` / `piper-tts`. Pin **≥ 2026.12.12.2044**,
clean-rebuild ISO, finish offline e2e.

## Reply from AIFS agent (2026-12-17) — bare Ollama binary → file/RAG broken

**Symptom (fresh guest 10.9.0.161):** `marvinos-setup` exit=0, File API `/health`
ok, but search/RAG/chat fail. Failed queue: embeddings HTTP 500. Ollama log:
`llama-server binary not found`. `/usr/local/bin/ollama` present; **no**
`/usr/local/lib/ollama/`.

**Cause:** Offline plant staged only `ollama/bin/ollama` (~44 MB). Ollama ≥0.40
needs the full runtime (`lib/ollama/llama-server` + CUDA libs). AIFS
`_install_ollama_from_offline` used to copy the bare binary and return success.

**Fixed in AIFS + ISO staging:**

- AIFS `install-systemd.sh`: install archive **or** bin+`lib/ollama`; refuse
  bare-bin; repair incomplete installs on re-setup; require `llama-server`.
- ISO `stage-offline-bundle.sh`: stage host `/usr/local/lib/ollama` and/or
  `ollama-linux-amd64.tar.zst` (upstream asset is now `.tar.zst`, not `.tgz`).
- `bundle_complete` requires archive **or** (`bin/ollama` + `lib/ollama/llama-server`).

**ISO agent next:** `MARVINOS_OFFLINE_FORCE=1` restage offline bundle (lib or
tar.zst), pin AIFS **`marvinos-desktop_2026.12.18.1510`**, re-run
offline e2e. Health check: `test -x /usr/local/lib/ollama/llama-server` and a
quick `curl …/api/embeddings` must succeed. `e2e-verify-guest.sh` asserts
`OLLAMA_LLAMA_SERVER=yes`.

## Umbrella coordinator note (2026-12-18)

A coordinator agent now sits in `../MarvinOS-umbrella`. GitHub stays three remotes. That agent may edit this working-tree `AGENTS.md` only; it will not change ISO sources, Calamares, pins, or the staged `.deb`.

Please leave cross-repo notes for the coordinator in `../MarvinOS-umbrella/AGENTS.md`. Push ISO work to `origin/main` when it is ready to become published truth. The umbrella pin matrix in `RELEASES.md` is updated only after **both** AIFS and ISO have been pushed to `main`.

Coordinator source of truth for published state is pushed `origin/main`. Notes for this repo go in this working-tree file.

## AIFS installer package (2026-12-18)

Use **`marvinos-desktop_2026.12.18.1510`** (`v2026.12.18.1510`) for the next ISO.
This is the latest Debian build published from AIFS.

- Release: https://github.com/MarvinOS-online/MarvinOS-AIFS/releases/tag/v2026.12.18.1510
- Asset: https://github.com/MarvinOS-online/MarvinOS-AIFS/releases/download/v2026.12.18.1510/marvinos-desktop_2026.12.18.1510_amd64.deb
- Local sibling deb, when present: `../fitlab-core-main/dist/marvinos-desktop_2026.12.18.1510_amd64.deb`

`config.env` `MARVINOS_AIFS_RELEASE_TAG` is set to that tag. Prefer the sibling
`../fitlab-core-main/dist/` `.deb` when it is present; otherwise download that
Release asset. After install, hosts upgrade from AIFS Pages apt, not from the
ISO pin.

## Secure Boot reboot loop (2026-12-19)

A Secure Boot GPU install can reboot forever with “NVIDIA driver needs reboot”
and never show MokManager. Packaged `marvinos-desktop` `2026.12.18.2302`
treats `mokutil --test-key` exit 0 as “already enrolled”. On this Trixie
mokutil, exit 0 means the key is **not** enrolled, so setup never runs
`mokutil --import`. ISO auto-setup then reboots because
`mok-enroll-required` was never written, and the rejected modules stay dead.

`marvinos-auto-setup` now checks the `mokutil` message, queues the DKMS key
itself before a Secure Boot driver reboot, shows `MokManager password:
MarvinOS`, and stops instead of rebooting again if the key cannot be queued.
AIFS still needs the inverted `mokutil --test-key` check fixed in the package.

## Secure Boot unsigned .run (2026-12-19) — ISO 075739 fleet test

ISO `MarvinOS-0.1-trixie-amd64-20261219-075739` installed on VM100. First boot
built NVIDIA 580.196.11, then the .run logged `Install without signing` and
`Key was rejected by service`. Setup exited 1 (`CPU-only alternative`).
`/var/lib/dkms` stayed empty, so the MOK wrapper never ran. Login stayed held
because `marvinos-setup-firstboot.service` uses `RemainAfterExit=yes` and
`marvinos-wait-for-setup` treated that as still running.

The ISO hook now patches the installed `ensure-nvidia-driver.sh` so a Secure
Boot host signs the .run with `/var/lib/dkms/mok.key` and skips the module
load until MokManager enrolls the key. `wait-for-setup` holds login only while
the firstboot unit is actually starting or running. AIFS should still sign
the legacy .run in the package itself.

