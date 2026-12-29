---
name: marvinos-vm-testing
description: >-
  Drive MarvinOS Proxmox VM100 installer/desktop tests with keyboard-only
  navigation and fixed VM hardware. Use when automating Calamares, GDM, boot
  selection, QMP/VNC testing, or any Proxmox VM install/reboot verification.
---

# MarvinOS VM testing

Product layout (umbrella + AIFS + this ISO):  
https://github.com/MarvinOS-online/MarvinOS — pin matrix in `RELEASES.md`.  
Do not edit AIFS sources from ISO work; bump `MARVINOS_AIFS_RELEASE_TAG` + umbrella pins when contracts change.

**BitTorrent ISO share:** after every successful ISO build and after every push
to `main` or `master`, seed the ISO with
`.cursor/skills/marvinos-torrent-iso-publish/SKILL.md`
(`./scripts/publish-iso-torrent-share.sh`). Public download + SHA256:
[`docs/DOWNLOAD.md`](../../../docs/DOWNLOAD.md).

## Timing budget (hard)

**Full e2e (DVD boot → Calamares → three-reboot setup → login) should finish in
about 15 minutes tops.**

**Hard rule:** If any single step is unchanged / stuck for **more than 7
minutes**, treat it as a failure — stop waiting, diagnose, and recover (or
report). Do not sit silently through long DKMS / download / wipe hangs.

Rough step caps (inside the 15 min total): Calamares install, LUKS→first
reboot, first-reboot NVIDIA, second-reboot stack/models, third→login. Offline
ISO assets exist so setup must **not** re-download multi‑GB models/drivers.

## Play Mr. Roboto (only two cases)

```bash
mpv --no-terminal --force-window=no "/home/john/Music/MP3 - all/Styx - Mr. Roboto.mp3"
```

1. **Ready for the user to test** — verified clean e2e (installer → LUKS →
   three-reboot → login), no known blocker.
2. **Hard stop — need help** — technical blocker you cannot fix; **stop all
   scripts/automation**, explain the problem, wait. Do not play Roboto and keep
   iterating.

If you can still work the problem, **do not** play Roboto. Setup bugs: append
`../MarvinOS-AIFS/AGENTS.md`; only Roboto if you must stop for the user.## Review vendor docs before Calamares / QMP changes

**Hard rule:** Before changing Calamares config, shellprocess, initramfs/LUKS
install paths, or QMP automation, read `docs/README.md` and the relevant files
under `docs/calamares/` and/or `docs/qemu-qmp/`. Upstream already documents the
Debian `live-*` → `update-initramfs` divert that emptied cryptroot.

## Host must not map VM100’s disk while the guest runs

**Hard rule:** On Proxmox (`10.9.0.54`), never leave `kpartx` / `cryptsetup` / `/mnt/marvinos*` mounts on `raid10/vm-100-disk-1` while VM100 is installing or booting. Concurrent host maps corrupt `/boot`.

Before start/reset/install:

```bash
ssh root@10.9.0.54 marvinos-host-release-vm100-disk
```

Boot oneshot `marvinos-release-vm100-disk.service` also runs that helper so maps do not survive a host reboot. The helper must **never** `dmsetup remove` the base LV `raid10-vm--100--disk--1` (only `…p1/p2/p3` and `marvinos-*` crypts).

## Hardware — never change it

VM hardware must **not** be changed. Ever.

Do not:

- Change boot order
- Delete or recreate disks, NICs, GPU (`hostpci`), CD, or other devices
- Detach/reattach disks or the CD just to switch between disk and ISO boot
- “Fix” boot by rewriting `qm set` hardware layout

Default layout (leave alone):

- Disk: `scsi0`
- CD: `ide2` as `none,media=cdrom` (empty CD drive present)
- Boot order: `scsi0;ide2`
- Firmware: OVMF + EFI vars with Secure Boot (`pre-enrolled-keys=1`, `ms-cert=2023k`) on VM100 and VM101. Recreating `efidisk0` wipes NVRAM, so the named `MarvinOS` EFI entry disappears until the next install; the boot menu is then **Hard Disk → DVD-ROM → Firmware** (**Down×1** for DVD). Screenshot to confirm.

Attach an ISO to `ide2` only when the user needs the installer media available; still do not change boot order or other hardware.

## Boot device selection

At the Proxmox / SeaBIOS / OVMF splash, **press Escape** and select the boot drive (disk or CD/DVD) from the menu.

That is the supported way to choose installer vs installed system. Do not rewire hardware to switch boot targets.

### Known-good OVMF sequence (VM100)

1. Reset the VM (`system_reset` / Proxmox Reset)
2. Wait until the framebuffer is live (OCR must **not** say `guest has not initialized the display`) — often **8–15s** after a cold `qm start`, not a fixed 6s
3. Press **Escape** once
4. Wait **1 second**
5. Choose **DVD-ROM** with Downs — count depends on the menu:
   - **Hard Disk → DVD-ROM → Firmware**: **Down×1**
   - Installed EFI **`MarvinOS`** first (`MarvinOS` → Hard Disk → DVD-ROM → Firmware): **Down×2**
   - One Down too many → Firmware Setup (language menu); **Up** once
6. Screenshot and confirm DVD-ROM is the highlight target before Enter.
   OCR often reads **`dud-rom`** for DVD-ROM — treat `dud-rom` / `dvd-rom` / `cdrom` as the DVD entry. Whole-menu OCR lists every row, so `dud-rom` alone does **not** mean DVD is highlighted.
   Wait until the menu OCR actually lists **Hard Disk** and **DVD-ROM**. A bare `please select boot device:` header made VM101 miss the installed **MarvinOS** EFI row (`marv inds`) and Down×1 booted LUKS on disk.
7. Press **Enter** (required — highlighting alone does not boot)

**Hard rule:** After that Enter, OCR must show the **live GRUB** menu (`MarvinOS Installer`, `enter: boot`). Bare `grub>` / “Minimal BASH-like line editing” is the **disk** stub (missed DVD). Firmware “Select Language”, `please unlock disk` / `cryptsetup`, or HD boot are also misses — reset and redo Esc → correct Downs → Enter. Never treat a soft OCR timeout as success on the boot menu.

### Live ISO GRUB (after DVD boots) — ALWAYS press Enter

**Hard rule:** When the MarvinOS live **boot screen / GRUB menu** appears
(`MarvinOS Installer (amd64)`, `MarvinOS Rescue (amd64)`, fail-safe, Utilities),
you **must press Enter** to start the live session. Default is the installer.
For snapshot restore, move to **MarvinOS Rescue (amd64)** then Enter. Confirm `/proc/cmdline` contains `marvinos.rescue=1`. With `marvinos-desktop` **2026.12.22.0018**, the live rescue password dialog is visible. If GNOME Activities stole focus (`No results` / typed password in the search box): **Escape** once (dialog stayed up on 2026-12-22), then **one click in the Password field**, type the passphrase, Enter. Snapshot list: click the target radio (keyboard Down/Space is unreliable until the list has focus). Then **Tab Tab** to OK → screenshot OK focused → **Space**. Confirm restore: **Tab** focuses No, **Tab** focuses Yes → screenshot Yes focused → **Space**. Do not restore the default first/safety row. After a previous restore of the same snapshot id, restore can fail with `Parked subvolume already exists: @.marvinos-prerestore-<id>`; delete those leftover `@`/`@home` prerestore subvolumes from a live terminal before retrying.
Highlighting the default entry is not enough — the menu will sit there forever
until Enter.

8. Screenshot and confirm the desired entry is highlighted (default is usually correct)
9. Press **Enter** again to actually boot that entry (mandatory)

Do not wait forever on a static GRUB screen — if the menu is visible, **Enter** is still required. Do not spam Escape (that drops disk GRUB into `grub>`). Do not “adjust” off DVD just because OCR also lists Firmware Setup on the same screen.

**Installed-disk `grub>`:** if Hard Disk boots straight to a `grub>` prompt (bash-like editing help), the EFI stub failed to load `/boot/grub/grub.cfg`. Do **not** spam Enter. Clear the line (`ctrl-u`), then:
`set root=(hd0,gpt2)` → `set prefix=(hd0,gpt2)/grub` → `insmod normal` → `normal` → Enter on MarvinOS. ISO `marvinos-install-grub` writes an `insmod`+`search --fs-uuid` stub under `EFI/MarvinOS/grub.cfg` and `EFI/BOOT/` so this should not recur on new installs.

## Application under test: Calamares

The live desktop launcher **Install MarvinOS** runs **Calamares** (Qt). MarvinOS uses the QML view modules where configured (`usersq`, `finishedq`, packagechooser, etc.).

Calamares *documents* Alt+letter mnemonics (underlined letters on buttons), but **on the GNOME live session Alt is unreliable** (bare Alt opens Activities / steals the following letter into the search box). Prefer the proven path below.

### Proven path (use this by default)

**Do not mouse-hunt buttons or coordinates.** Absolute clicks for Next/Cancel/fields miss and scramble the UI.

1. **One focus click** so Calamares has keyboard focus — then screenshot to confirm.
   - **Preferred target: center of the window title bar** (“MarvinOS Installer”) — activates the window without changing any settings.
   - Alternative: empty chrome far from lists, maps, checkboxes, combos, and footer buttons.
   - **Never** click list rows, maps, passphrase fields, checkboxes, or Next/Cancel to “focus.”
2. If the page defaults are already what we need → use the **keyboard shortcut** (**Alt+N** Next, **Alt+B** Back, **Alt+C** Cancel, **Alt+I** Install). Focus first; never send Alt with no focused Calamares window (GNOME Activities will steal it).
3. If fields need filling → **Tab** / **Shift+Tab** between controls, type values, **arrow keys** in lists. One key, then look.
4. For focused buttons/checkboxes **without** a usable shortcut → **Space**.

If Alt opens Activities: **Escape**, title-bar focus-click again, retry the chord once. Still wrong → Tab to the control → Space. Never fall back to clicking Next/Cancel.

If a stray dialog opens (e.g. Location **Change…**): **Escape**, title-bar focus-click, continue.

When you discover a working sequence for a page, **update this skill immediately**.

### Calamares keyboard shortcuts

| Action | Keys | Notes |
|--------|------|--------|
| Next page | **Alt+N** after focus-click | Defaults already OK → shortcut, don’t Tab the whole page |
| Back page | **Alt+B** after focus-click | |
| Cancel / quit installer | **Alt+C** after focus-click | Confirm dialog: Tab/Space No or Yes |
| Install (Summary) | **Alt+I** after focus-click | |
| Done / finish actions | **Alt+D** or Tab → Space | |
| Move between controls | **Tab** / **Shift+Tab** | When filling fields |
| Lists / radios / combo rows | **Arrow keys** | |
| Activate focused button / checkbox | **Space** | When no shortcut / shortcut failed |
| Activate default / focused dialog button | **Enter** | |
| Close overlay / decline cancel dialog | **Escape** | |

Do **not** press **Alt alone** (no second key in the same chord) — that opens GNOME Activities.

### Critical: `usersq` Tab focus bug

On the **Users** page (`usersq`), Tab often **only cycles the bottom bar** (Back / Next / Cancel) and **never reaches** name, login, hostname, or password fields. This matches upstream Calamares issue behavior (Tab stuck on footer buttons).

**Hard rule:** Prefer keyboard everywhere (Tab / arrows / Space). Do **not** drive Partitions, Extras, Summary, or LUKS passphrase fields with the mouse beyond a single window-focus click.

**Mouse exceptions (focus only — never buttons):**

1. **Any Calamares page:** one click on the **title-bar center** (or inert chrome) before Alt+letter / Tab / Space.
2. **Users (`usersq`):** one click into the first text field (Full name) to break the Tab trap — verify focus by typing.
3. **Partitions LUKS:** one click into the **Passphrase** box when Tab cannot reach it — then Tab to Confirm and type; never click Next/Encrypt/disk map.
4. From then on, **keyboard only**: Tab between fields, type values, Space for checkboxes; Alt+N only after Tabbing out of password boxes.
4. Fill **one field**, look/OCR, then Tab to the next — never mouse each field.
5. Never Alt+N while a password field is focused (types a literal **`n`**).

Do **not** mouse LUKS passphrase fields, encrypt checkboxes, or footer buttons — Tab / arrows / Space / Alt+letter only.

### Users page validation gotchas

- Next stays disabled until full name, login, hostname, and matching passwords are valid.
- **Validate password quality** starts **checked** (`allowWeakPasswordsDefault: false`). Next stays disabled until backend `userPasswordValidity` is Valid (libpwquality score ≥40, not just length ≥8). `Abc12345` fails the dictionary check — e2e uses `M4rvinOS9Test42`. Uncheck Validate only if you must keep a weak password.
- **Optional root password** on Users: leave both blank to disable root (usersq plants `/tmp/marvinos-root-disable.flag`; always-run `marvinos-maybe-disable-root` locks root — never `${gs[reuseRootPassword]}`, booleans are not expanded). If set, same quality rules as the user password (plants keep flag).
- **Autologin checkbox** (“Log in automatically…”): usersq sets GS + adds the user to group `autologin`. Stock Calamares `displaymanager` is replaced by `marvinos-displaymanager`, which must write GDM `AutomaticLogin*` from that group (or `/var/lib/marvinos/autologin-user`). Without that, the checkbox is a no-op. Note: `marvinos-wait-for-setup` still holds the greeter through first/second reboot — autologin applies when login is released (after `setup-completed`).

### Installed desktop defaults (apply-install-profile)

- Dock favorites: Chromium → Nautilus → `com.marvinos.Files` → `com.marvinos.Chat`
- Dash to Dock package + `enabled-extensions` UUID `dash-to-dock@micxgx.gmail.com`
- Titlebar: `appmenu:minimize,maximize,close` (min/max on the right)
- App folders: Accessories + Utilities + Settings (system dconf; new users inherit). **MarvinOS Setup** (`marvinos-finish-setup.desktop`) lives in the **Settings** folder — not top-level Activities.
- Plymouth: live ISO may show “Please wait. The installer is loading.”; **installed** theme/initrd must strip that (`install-wait-message.sh installed` from `marvinos-rebuild-initramfs`, which must still run `update-initramfs` after live purge removes `.orig`). Do **not** ship a `local-bottom` `plymouth hide-message` hook — it hung boot after LUKS unlock on QEMU (framebuffer stuck on “set up successfully”).
- GNOME Backgrounds: branding hook strips all `gnome-background-properties/*.xml` except `marvinos.xml`, removes desktop-base theme `wallpaper/` trees and non-`marvinos` dirs under `/usr/share/backgrounds`, and purges `gnome-backgrounds`. Do not re-add that package to Accessories.
- zramswap: `zram-tools` is in base packages; `zramswap.service` enabled via `multi-user.target.wants` + Calamares `services-systemd`. e2e asserts package + enabled/active + `swapon` shows a zram device.
- Guest IP after install: discover by VM MAC. Idle GDM often has no ARP entry — if neigh is empty, ping-sweep `10.9.0.1–254` then re-read neigh. Do **not** assume the default `10.9.0.153`. Parallel e2e: `E2E_VMID=100` (thick/GPU) and `E2E_VMID=101` (thin/no GPU); keep `E2E_PROFILE=desktop`. Thin verify expects `MARVINOS_MODE=thin` and local qdrant/ollama/whisper inactive.
- LUKS unlock splash (`aaa-marvinos-luks-hint`): require an **active** `/cryptroot/crypttab` mapping line — Debian always plants an empty crypttab file, so file-existence checks false-positive on non-LUKS boots. E2E: `E2E_NO_LUKS=1` unchecks Encrypt at checkbox ≈(205,595); postinstall watch exits **19** on any unlock splash (`FALSE_LUKS_SPLASH`).
- Extras rows (1280×800): click the **label**, not the checkbox. QML MouseArea ignores checkbox hits. Headless ≈(500,246), OpenSSH ≈(500,298), Random-wipe ≈(500,380). y=222 hits Full Graphical.
- Wipe **default** follows Partitions Encrypt (`packagechooserq.qml` `applyEncryptionWipeDefault`): LUKS → wipe on; plain → wipe off. User can still toggle. E2E: uncheck wipe only on LUKS path (`E2E_NO_LUKS=0`); non-LUKS leaves wipe off.
- Wipe skip for e2e: plant `/tmp/marvinos-skip-luks-wipe` + `printf skip >/tmp/marvinos-luks-wipe.pref` in the live session (and sticky ids without `luks-wipe`). Do **not** type `marvinos.skip_luks_wipe` into live GRUB via QMP — it corrupts the cmdline. Summary may still list wipe in OCR; proceed only after skip plant so `marvinos-luks-prep-wipe` no-ops.
- Postinstall LUKS OCR: match unlock *prompt* phrases only — never bare `luks-` (success lines also contain the UUID and caused password spam).
- Live slim `NoDisplay`/`Hidden` undo is **allowlisted** on desktop installs (Settings/Tweaks/utilities show); control-center `gnome-*-panel.desktop` and junk helpers stay hidden so the app grid is not flooded
- **Show passwords** helps verify both boxes match before Next.

### One-step, look, next-step

Do not batch many Tabs or blind Alt+N spam.

1. Press **one** key (or one short chord).
2. Screenshot / inspect where focus and values are.
3. If wrong control: **Shift+Tab** (or Tab) once and look again.
4. When filling: complete **one** field → verify text on screen → then move to the next field.

## GNOME live session (around Calamares)

| Action | Keys |
|--------|------|
| Activities / app search | **Super** (Meta) |
| Close Activities / dialogs | **Escape** |
| Switch windows | **Alt+Tab** |
| Terminal | **Ctrl+Alt+T** (if available) |

Launch installer: Super → type `Install MarvinOS` → Enter (or use the desktop icon).

## Keyboard UI automation (general)

**Focus-click → keyboard shortcut when defaults are ready; else Tab to fill; Space for shortcut-less buttons.**

Mouse: **focus only**. Never click Next/Cancel/lists to “find” controls.

**Living document:** when a page needs a newly discovered working sequence, append it here the same turn you prove it.

### Do not stall on a ready Calamares page

**Hard rule:** If the sidebar already shows a Calamares step (Welcome / Location / …) and the window is visible, **advance immediately** — do not keep screenshot-polling for a perfect OCR phrase.

OCR frequently truncates or rewrites the title:

- `Marvin Installer` / `MarvinOs Installer` / `Calamares installer for MarvinOS` — all mean Calamares is up
- Do **not** require the literal contiguous string `marvinos installer` before acting

**Stuck detector (page):** if 2–3 consecutive shots show the same step (e.g. Welcome + American English) with no page change, you are stuck — Escape (if needed), title-bar focus, shortcut. Never sit in a wait loop once Welcome is readable.

**Poller watchdog (1 minute):** OCR/QMP wait loops get stuck often (Activities overlay, frozen fb, LUKS unlock ignored, “waiting for desktop” while Calamares is already up). **Hard rule:** if the normalized OCR fingerprint is unchanged for **1 minute**, reconnect QMP and recover (Esc, title-bar focus + shortcut, GRUB Enter, or **type the LUKS passphrase**) — do not leave a poller running forever on identical frames. Shared helper: `scripts/e2e_qmp_poller.py` (`STUCK_SECS=60`). Install-progress watches are fine while the percent/log text keeps changing; the watchdog still fires if that freezes. Seeing `MarvinOS: unlock disk` / `please unlock disk` means type the passphrase immediately — do not keep OCR-polling.

**GNOME Activities overlay:** top bar `Type to search` and/or a dimmed overview behind Calamares means Activities stole focus. **Escape** once, title-bar focus-click, then Alt+letter. Bare Alt without focus opens Activities again.

### Page notes learned in testing

| Page | Working sequence |
|------|------------------|
| Welcome | If `Type to search` / Activities: **Escape** (typing into Activities shows “No results” and never hits the language combo). Title-bar focus-click → **Alt+N** (American English already selected). English body text (`welcome to the calamares`) is enough — OCR often misses the combo label. Ready when sidebar says Welcome — do not wait for perfect title OCR. **Do not sit in a live-desktop wait loop once Calamares Welcome is visible** — advance immediately (Esc → title-bar → Alt+N). If Alt+N no-ops, Tab to Next → Space. |
| Welcome language stuck / foreign UI | **Do not trust OCR of the language combo** (it misreads Norsk Bokmål as “American English”). Always force: title-bar → combo `(370, 695)` → ctrl-a/backspace → type `American English` → Enter → Esc → prove English body → **then** Alt+N. If UI still flips foreign after Next: Proxmox **Reset**, re-boot DVD, force language again. Wrong combo click near `(220,700)` hits About. `scripts/e2e-ensure-english.py` always forces the combo. |
| License | **Four required** accepts (AGPLv3, AS-IS, NVIDIA Driver, NVIDIA CUDA/cuDNN) — Next stays disabled until all are checked. Optional third-party notices may appear unchecked. Title-bar focus → **Tab → Space** four times (skip optional if needed) → title-bar → **Alt+N**. OCR: `agpl` / `as-is` / `nvidia` / `cuda` / `license` / `accept`. Do not click red-outline checkboxes (miss often). |
| Location | **Esc** cancels the System Locale Setting popup (never **Alt+C** — that quits Calamares). Then you are on the Location page — **just Alt+N** (Next shortcut). Defaults are already fine. No map/Region/Zone/Change… clicks; **no title-bar focus-click** (reopens the locale dialog). If UI already flipped foreign: treat as Welcome language stuck — **Reset** and restore American English on Welcome before continuing (do not chase foreign Next mnemonics). |
| Keyboard | **Do not product-pin layout.** Automation has mistyped layouts (cn / Serbian / Hebrew) by clicking/typing the wrong pane. Default path: screenshot → if left list already shows English (US) + US keycaps, title-bar → **Alt+N** only — no list clicks, no filter typing. If wrong layout: **do not** abs-click + type a filter (that selected cn/Hebrew/Serbian). Try Tab/arrows into the layout list, or one careful click on the **already-visible English (US) row** (not the model combo, not the test field), then prove highlight + type `Abc12345` in the test box → title-bar → **Alt+N**. |
| Partitions | Prefer **Erase disk** + Encrypt. **Never Alt+C here** — Cancel’s mnemonic toggles **Encrypt**. Branding uses `windowExpanding: fullscreen` (maximized). Passphrase/confirm fields ≈Y**585–600** (above disk bars; Y≤560 empty, Y≥620 hits Current map). Passphrase **(480, Y)** → Confirm **(760, Y)**. Prove green check + Next → sidebar logo focus → **Alt+N** (never while focus in pw). Footer Next is **(1135, 785)** — **(1080, 775) hits Back**. Treat Keyboard after Partitions as Back mishit. |
| License | Four required checkboxes (AGPL, AS-IS, Driver, CUDA/cuDNN). Title-bar → Tab/Space ×4 → **Alt+N**. |
| Users | Fullscreen: click Full name `(520,125)` then **Tab chain** (Login→Hostname→Show-pw→PW→Confirm). Abs-clicks on Hostname/PW miss and type the password into Login (`bc12345`). After passwords: click Reuse band Y**430–455** x255, then Validate band Y**500–575** x255 (weak PW blocks Next). Sidebar → **Alt+N**. |
| Extras | Click row **labels**, not checkboxes. Wipe label `(500,380)` once. Plant skip via Alt+F2 **`touch /tmp/marvinos-skip-luks-wipe`** (bare touch — `bash -c touch /path` does **not** create the file) plus sticky ids **without** `luks-wipe` + `pref=skip`. GS defaultOn wipe still runs wipe if skip file missing (install stuck at 1% on tea/lunch i18n). Desktop: SSH label `(500,298)`. Headless: Headless label `(500,246)` then confirm the after-shot shows Headless checked. Sidebar → **Alt+N**. Summary must not list `luks-wipe`. |
| Live GRUB | OCR often mangles footer (`Live, Boot Menu` → `live, boot nae`); match `boot menu` / `live, boot`. Menu text may be invisible (black box) — keys still work. E2E: **`e`** → End → append `marvinos.skip_luks_wipe` → **Ctrl-x** (wipe script honors cmdline). |
| QMP type_text | Map `/`→`slash`, `-`→`minus`, `'`→`apostrophe`, `"`→`shift+apostrophe`, `%`→`shift+5`, `>`→`shift+dot`. Bare `key("/",…)` is **not** a valid qcode — wipe skip `touch /tmp/…` was a no-op until fixed. |
| Extras sticky | `/tmp/marvinos-extras-ids` must win over GS. Wipe-skip plant must keep `headless,ssh` on headless runs — rewriting sticky to bare `ssh` after Summary installed VM102 as desktop. |
| Summary | Body must say `this is an overview` / `ready to install`. Title-bar → **Alt+I**. Confirm “Install Now”: **Space**. Never match bare sidebar `summary`/`install`. |
| Users stuck | If Alt+N types into Full name (`marvinnn`): passwords/validate failed or focus still in a field. Re-fill passwords (Confirm→Shift+Tab), uncheck Validate once, click Full name, then Alt+N. |
| Live GRUB | Enter (mandatory) |
| Live phase-one checks | Do **not** type into Calamares Welcome — the language combo eats keys (2026-12-23: Ctrl+Alt+T never opened a terminal; typing flipped Welcome to Esperanto). Cancel Calamares (logo focus → Alt+C → confirm), then Alt+F2 → `gnome-terminal`. Live SSH stays closed, so probe 22/8443/8444 from the LAN and read nft/fwupd from the terminal OCR. |
| OVMF DVD | Esc → Down×2 → Enter |
| Post-reboot frozen fb | After first→second or second→third reboot, OCR can stick forever on early dmesg (`usb 1-1: qemu usb tablet` at ~5.38s) while the guest is actually at LUKS/login. Kill any QMP watcher, `system_reset`, wait for real GRUB/LUKS OCR (ignore USB-tablet-only frames), unlock, continue. Do not wait hours on identical USB-tablet frames. |
| Finished → Restart | After `installation complete` / `marvinos is installed`, title-bar → **Alt+R**. Norwegian UI (`Omstart`) may ignore Alt+R — Tab to Restart → Space, or `system_reset` if still on Finished. **Keep the ISO on ide2** through first/second reboot (product also tells the user not to remove media yet); detach only after `setup-completed` / login. `marvinos-reboot-after-install` must **not** eject the medium. |
| Offline plant | Calamares `shellprocess@marvinos-offline-bundle` must **not** use `${ROOT}` on the command line (undefined → silent skip). Script self-discovers `calamares-root-*`. Marker: `/var/lib/marvinos/offline-bundle-installed`. Headless runner: `scripts/e2e-run-and-report.sh` (boot → install → three-reboot → `e2e-verify-guest.sh` log asserts). **Ollama must be a full runtime:** stage `ollama/lib/ollama/llama-server` (from host `/usr/local/lib/ollama`) and/or `ollama/ollama-linux-amd64.tar.zst` — bare `ollama/bin/ollama` alone makes setup “succeed” while embeddings/generate 500 (`llama-server binary not found`). After restage, assert `test -x /usr/local/lib/ollama/llama-server` on the guest. Force restage with `MARVINOS_OFFLINE_FORCE=1`. |
| Install-profile / fail2ban | **Calamares 3.3 `instances:` requirement:** EVERY `shellprocess@<id>` in `settings.conf` `sequence:` MUST have a matching entry under `instances:` (`id`, `module: shellprocess`, `config: shellprocess_<id>.conf`) — without it, Calamares 3.3 silently skips the job! Also never require `${gs[…]}` / `${ROOT}` on jobs that must run. Post-install **must** have `/var/lib/marvinos/install-profile`, non-empty `/var/lib/marvinos/packagechooser-ids`, and `/var/log/marvinos/apply-install-profile.ran`. **Headless purge trap:** never purge `wireplumber`, `adwaita-icon-theme`, `at-spi2-core`, or `desktop-base` — `marvinos-desktop` depends on `wireplumber` + `gir1.2-gtk-4.0`/`adw-1`. |
| Install progress OCR | Do **not** treat `"failed" in t and "install" in t` as Calamares failure when OCR also shows GNOME **connection failed** / NM activation dialogs (offline e2e). Esc those dialogs; keep waiting for `installation complete`. |
| Welcome language | Always force American English via combo before Next (`e2e-ensure-english.py`); OCR of the combo label is unreliable. |
| GDM login OCR | English `not listed?` or Norwegian `ikke pa listen?` / `ikke på listen?` both mean login is ready. |
| First-reboot hang after driver | Detail log ends with `Or: sudo marvinos-setup -y -r` / `MARVINOS_REBOOT_REQUIRED=1` and auto-setup.log has `received TERM` with **no** `marvinos-setup exit=` → `on_signal` used to require `!nvidia_ok` and skipped `second-reboot` while `nvidia-smi` already looked OK. Wait-for-setup then held forever on stale `first-reboot` phase. Fixed in `marvinos-auto-setup` / `marvinos-wait-for-setup` (ISO 20261212-023116+). |
| Secure Boot MOK password | After NVIDIA DKMS on Secure Boot, first boot **does not reboot** until Enter is pressed. Auto-setup stops GDM and the tty1 log tail, clears the screen, and shows an 80-column text page: `MokManager password: MarvinOS`, the Enroll MOK steps, and `Press Enter to reboot`. Keyboard: **Enter**. Do **not** treat this page as MokManager (`enroll mok` also appears in the password steps). If Secure Boot is off, or no MOK enrollment is required, the guest reboots with no prompt. Thin/headless VMs with no NVIDIA GPU never show this password. |
| Secure Boot MokManager | After that confirmed reboot, shim shows a **solid blue** splash (`Shim UEFI key management`, ~10s). Poll QMP PPM blue-ratio only — OCR/convert is too slow and misses the window. Send **one** `spc` (or `ret`) with QMP `hold-time` ~350–400ms. Do **not** spam extra Enter: the menu default is **Continue boot**. Proven keys: Down → **Enroll MOK** → Enter; Down → **Continue** → Enter; Down → **Yes** (default is **No**) → Enter; type `MarvinOS` → Enter; **Reboot** is already highlighted → Enter. Tesseract often misses the low-contrast **Password:** box and only reads `Enroll the key(s)?` — still type `MarvinOS` once Yes was confirmed. After a good password the next menu is **Reboot** (already highlighted); Enter. Missed timeout discards the pending MOK (`mokutil --list-new` empty). Start the watcher **before** reboot. |

### Verified click coordinates (1280×800 framebuffer)

Save new working coords here the moment they are proven (bullet appears / text appears in field). Do not reuse guessed coords.

| Target | x | y | Notes |
|--------|---|---|--------|
| Calamares focus (fullscreen) | **90** | **72** | Fullscreen has **no WM title bar** — click product **logo / top of left sidebar** only. Old windowed title-bar `(640,95)` hits content and breaks Alt+N. |
| Partitions → Passphrase / Confirm | 480 / 760 | **585–600** | Measured fullscreen 1280×800. Fields just above disk bars. Never Alt+C. |
| Users → Full name / Login / Hostname | 520 | **125 / 187 / 275** | Measured fullscreen. Old (520,155) missed between name+login. |
| Users → Password / Confirm | 400 / 800 | **378** | Side-by-side. Type without ctrl-a on empty. |
| Users → Reuse root | 255 | **443** | While root section visible. |
| Users → Validate quality | 255 | **514** | Click **after** Reuse (layout shift). Must uncheck or Next stays disabled. |
| Extras → Headless / SSH / wipe | **500 / 500 / 500** | **246 / 298 / 380** | Click the row **label**. Measured 2026-12-19. y=222 hits Full Graphical. |
| Footer Next | **1135** | **785** | Measured: Back≈1045, Next≈1135, Cancel≈1230. Old (1080,775) was Back. |
| Welcome → language combo | 370 | 695 | Opens list; type `American English` + Enter. Wrong click near `(220,700)` hits About. |
| Extras → Headless row | 500 | 246 | Click row label inside card (`x≈300..1160`) — `MouseArea` calls `box.toggle()` once; **do NOT send Space afterwards**. y=222 hit Full Graphical. |
| Extras → OpenSSH row | 500 | 298 | Click row label inside card — **no trailing Space**. |
