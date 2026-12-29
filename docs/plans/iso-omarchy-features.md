# ISO / installer features plan

Status: **phase one scheduled**. Firewall, fwupd, and timed sudo are in
phase one. cidata, dual-boot, and factory reset are deferred. Do not
treat this file as implemented product behavior. Interactive erase-disk
install remains the published default.

Owners:

| Work | Owner |
|---|---|
| Firewall, cidata, dual-boot, timed sudo, fwupd image policy | MarvinOS-ISO |
| Web Console `:8444`, peer gateway `:8443`, later LAN-share service | MarvinOS-AIFS |
| Product map, public pin notes, home/lab wording | MarvinOS umbrella |
| AIFS `.deb` pin / restage | ISO, only after a published or owner-approved package |

Phase one sequencing:

1. Default-deny firewall
2. fwupd
3. Timed passwordless sudo

Deferred past phase one:

4. cidata unattended install
5. Dual-boot / free-space install
6. Factory reset / prepare-for-another-owner

Firewall and fwupd are image policy. Published docs keep erase-disk as
the human default. cidata and dual-boot stay unpublished until a later
phase.

Out of scope here: AIFS runtime features (snapshot-before-update, OCR/QR,
LAN-share implementation, Files disk-space UI, `marvinos` CLI,
crash-to-Chat), AIFS pin bumps except “restage later if AIFS publishes a
new `.deb`”, Hyprland, cloud agents, gaming stacks.

Product constraints this plan keeps:

- Default install: LUKS1 + btrfs `/`, plain ext4 `/boot`, FAT ESP, GNOME,
  offline plant, three setup reboots, Secure Boot MOK password `MarvinOS`
- Desktop SSH off by default; headless still forces OpenSSH + fail2ban
- Install-time passwordless sudo stays off and testing-only
- Home/lab only; LAN must still reach `:8444` and `:8443` from anybody
  who can reach the machine. Those ports are not limited to fleet members.
- Snapshot layout stays `@` + `@home` on LUKS btrfs; no second restore
  procedure
- Public docs stay generic

---

## 1. Status, owners, and sequencing

This document is the ISO implementation plan. Phase one covers firewall,
fwupd, and timed sudo. cidata and dual-boot stay deferred.

Published default until later proof:

- Human path: boot installer media → Calamares → **Erase disk** → LUKS
- Automated path today: the same erase-disk install, driven by the
  existing VM test skill
- Dual-boot and cidata stay unpublished / lab-only until their tests pass

AIFS pin: leave `config.env` as it is. If AIFS later publishes a `.deb`
that documents a LAN-share port or a rescue dual-boot contract, restage
then. Do not rebuild the ISO from this plan alone.

---

## 2. Current-state inventory

### Installer and disk layout

| Item | Current state | Path |
|---|---|---|
| Partition UI | Erase only. Manual off. Alongside/Replace off | `config/includes.chroot/etc/calamares/modules/partition.conf` |
| Default choice | `initialPartitioningChoice: erase` | same |
| Layout | ESP + ext4 `/boot` 1024MiB + LUKS btrfs `/` | same `partitionLayout` |
| LUKS | `luksGeneration: luks1`, encrypt on, pre-checked | same |
| Min disk | `requiredStorage: 15` (GiB) | `partition.conf` and `welcome.conf` |
| btrfs subvolumes | Calamares default `@` / `@home` (ISO `mount.conf` has no override) | `docs/calamares/modules/mount.conf` (sample); installed `fstab` uses `subvol=@` and `subvol=/@home` |
| Bootloader | GRUB EFI, fallback loader on | `bootloader.conf` |
| os-prober | Package in installer list; `GRUB_DISABLE_OS_PROBER: "false"` | `scripts/configure-live-build.sh`, `grubcfg.conf` |
| Unattended | None. Live autostart always opens Calamares unless rescue | `usr/sbin/marvinos-live-autostart`, `usr/bin/calamares-install-marvinos` |

### Profiles, SSH, sudo

| Item | Current state | Path |
|---|---|---|
| Extras ids | `full-desktop`, `headless`, `ssh`, `luks-wipe`, `passwordless-sudo` | `packagechooser.conf`, `packagechooserq.qml` |
| Profile apply | Headless purges GUI, forces SSH+fail2ban; desktop SSH only if `ssh` id | `usr/sbin/marvinos-apply-install-profile` |
| Permanent NOPASSWD | Writes `/etc/sudoers.d/marvinos-nopasswd` | `usr/sbin/marvinos-apply-extras` |
| SSH packages | `openssh-server` + `fail2ban` in base list | `scripts/configure-live-build.sh` → `marvinos-base.list.chroot` |
| Host keys | Generated on boot | `marvinos-ssh-hostkeys.service` |
| Firewall | None shipped | — |

Package lists are rewritten by `scripts/configure-live-build.sh`. Add
packages there, not only in generated `.list.chroot` files.

### First boot / rescue / docs / tests

| Item | Path |
|---|---|
| Auto-setup, three reboots, MOK password | `usr/sbin/marvinos-auto-setup` |
| Rescue launcher | `usr/bin/marvinos-rescue`, GRUB **MarvinOS Rescue** |
| Snapshot restore engine | AIFS `marvinos-snapshot-rescue` (not ISO-owned) |
| User install guide | `docs/user/Install-MarvinOS.md` (and chroot help copy) |
| User guide | `docs/user/MarvinOS-User-Guide.md` |
| Health checks | `AGENTS.md` post-install section; `scripts/e2e-verify-guest.sh` |
| VM skill | `.cursor/skills/marvinos-vm-testing/SKILL.md` |

### Ports AIFS already documents

| Port | Service |
|---|---|
| **8444** | Web Console (`MARVINOS_WEB_PORT`) |
| **8443** | Peer gateway (`MARVINOS_PEER_PORT`) |
| unix | File API `/run/marvinos/file-api.sock` |
| 127.0.0.1 | Ollama 11434, Whisper 9000, TTS 8000, desktop agent 8765 |

No firewall exists today, so those LAN ports work because the host
accepts inbound traffic by default.

---

## 3. Proposed Calamares, package-list, systemd, and first-boot changes

### 3.1 Firewall — nftables

**Phase one.** Default-deny inbound. Open **8443** and **8444** to
anybody on the LAN. Open **22** when SSH is installed/enabled; otherwise
deny 22. Deny every other inbound port. Do not track fleet members in
the firewall.

**Decision: nftables**, not ufw.

Debian Trixie already treats nftables as the native packet filter.
`nftables.service` can be enabled in live-build and on first boot
without an extra Ubuntu-style frontend. Rules stay in one ISO-owned
table that Extras, headless, and later AIFS drop-ins can reload.

ufw is easier for “allow 22”, but it is a frontend, pulls its own
defaults, and is a poorer fit for named LAN-only product ports plus a
future drop-in directory.

Proposed files (implementation later):

- Package: add `nftables` in `scripts/configure-live-build.sh` base list
- Rules: `config/includes.chroot/etc/marvinos/nftables.conf` (or
  generated by the helper from a small policy file)
- Helper: `/usr/sbin/marvinos-firewall` — `status`, `reload`,
  `allow ssh`, `deny ssh`, `allow-lan <name>`
- Unit: enable `nftables.service` on live and installed images
- First boot: `marvinos-apply-install-profile` reloads the table after
  SSH policy is known
- Drop-ins: `/etc/marvinos/firewall.d/*.nft` or a tiny YAML/key=value
  file per service (see §4)

Live ISO: **yes, firewall the live session too**, same default-deny
inbound. The live image currently ships `openssh-server`. Live SSH is
not a published feature; keep it closed unless a lab marker enables it.
Calamares does not need inbound ports.

Installed default (desktop, SSH extra off):

- Inbound default drop
- Loopback accept
- Established/related accept
- ICMPv6 neighbor discovery / required ICMP accept
- DHCP client traffic accept
- LAN TCP **8444** and **8443** accept
- SSH closed

Installed headless or Extras `ssh`:

- Same as above, plus LAN TCP **22**
- fail2ban stays coupled to SSH as today

Outbound stays open enough for DHCP, DNS, NTP, and later apt/LVFS when
the user is online. This product is not a locked-down outbound appliance.

User-facing control (not a public-server wizard):

Desktop:

- Settings-quality helper, or a small **MarvinOS Firewall** item:
  status, SSH on/off (opens 22 only on LAN), restore defaults
- Enabling SSH still installs/enables OpenSSH + fail2ban
- No “allow from anywhere” toggle in v1

Headless / SSH:

```bash
sudo marvinos-firewall status
sudo marvinos-firewall allow ssh    # LAN 22 + fail2ban; still not a public bind story
sudo marvinos-firewall deny ssh
```

Docs must keep saying: home/lab only; do not publish these ports on the
public internet. Opening SSH does not make MarvinOS an internet server.

e2e today reaches the guest over SSH after Extras `ssh` is checked.
Keep that path:

- Desktop e2e still checks **OpenSSH**
- Firewall then allows LAN 22 because SSH is enabled
- Verify script asserts nftables active, 8444/8443 LAN rules present,
  and 22 open only when SSH is enabled
- Optional later: console-only verify for a desktop install with SSH
  left off; not required for the first firewall slice

Calamares: no new wizard page. Firewall is image policy.

Shellprocess: if a new `shellprocess@marvinos-firewall` job is added,
it needs a matching `instances:` entry and must not use `${gs[…]}` or
`${ROOT}` on a must-run command.

### 3.2 Unattended install from cidata

**Deferred past phase one.**

**Decision: MarvinOS schema on a FAT volume labeled `cidata`.** Do not
adopt full cloud-init / NoCloud. A small YAML file is enough, works
offline, and can name LUKS, extras, and the target disk.

Detection (live only):

1. `marvinos-live-autostart installer` looks for a filesystem labeled
   `cidata` that is not the live medium
2. If `marvinos-install.yaml` is present and valid, skip the Calamares
   window and run `/usr/sbin/marvinos-cidata-install`
3. If the file is missing or invalid, fall through to interactive
   Calamares and log why
4. Rescue (`marvinos.rescue=1`) ignores cidata

The unattended installer must reproduce the same disk layout and then
run the same late jobs Calamares already uses: extras plant, install
profile, display manager, extras apply, offline bundle, initramfs
rebuild, GRUB. Prefer calling those existing scripts over a second
package policy.

Interactive Calamares remains the human default. cidata is for VMs and
lab rebuilds.

Safety is in §7. Schema example is in §5.

MOK: cidata cannot skip the Secure Boot password screen. Auto-setup
still shows `MokManager password: MarvinOS` and waits for Enter.

Three-reboot setup stays unchanged after the installer reboots.

### 3.3 Dual-boot / free-space install

**Deferred past phase one.**

**Decision: enable Alongside. Keep Replace off. Keep Manual off.**

Alongside covers the Windows + free-space case without making Manual
the default. Replace destroys a chosen partition and is easier to
mis-click. Manual stays hidden for the same reason it is hidden today.

Alongside must still produce:

- FAT ESP (reuse the existing ESP when one is present)
- plain ext4 `/boot` (~1 GiB)
- LUKS1 + btrfs `/` with `@` and `@home`

Encryption stays on by default. The new MarvinOS root is a new LUKS
volume; Windows/BitLocker volumes are left alone.

ESP policy:

- Prefer **reuse** the existing EFI System Partition
- Install MarvinOS GRUB/shim beside the other OS (`EFI/MarvinOS`, plus
  fallback `EFI/BOOT` only when that does not smash the other loader)
- Create a new ESP only when none exists or the existing one is too
  small / not FAT
- Firmware that mishandles two ESPs is why reuse is the default

GRUB: keep `os-prober` and `GRUB_DISABLE_OS_PROBER: "false"` so the
MarvinOS menu can offer Windows. Document that a Windows update can
reorder firmware boot entries.

`requiredStorage: 15` stays the published minimum until the owner
raises it. Alongside needs at least that much **free** space, plus
room for `/boot` and the new LUKS root. Warn in docs if free space is
tight.

Rescue / snapshots: ISO still launches AIFS rescue. Dual-boot must not
invent a second restore procedure. Rescue must unlock the MarvinOS
LUKS volume, not a BitLocker volume. Snapshot restore of a **shared
ESP** is an AIFS contract question (see §11): today’s restore extracts
the whole `esp.tar.zst` onto `/boot/efi`.

e2e automated default stays **erase-disk**. Dual-boot tests need a
prepared disk with another OS or a stand-in EFI payload.

Docs: update `docs/user/Install-MarvinOS.md` and both copies of the
user guide only after Alongside has been proven. Until then, published
install docs stay erase-disk.

### 3.4 Timed passwordless sudo

**Phase one. Decision: ISO-owned.** This is sudoers plus a small helper. AIFS does
not need to own it. If a later AIFS CLI wants a grant command, it can
call the ISO helper.

Keep the install extra as the permanent testing switch
(`/etc/sudoers.d/marvinos-nopasswd`). Add a **separate** day-2 grant:

| File | Meaning |
|---|---|
| `/etc/sudoers.d/marvinos-nopasswd` | Permanent testing extra from install |
| `/etc/sudoers.d/marvinos-timed-sudo` | Day-2 grant; never written by default install |

Durations: **15 minutes**, **1 hour**, or **until reboot**.

Helper: `/usr/sbin/marvinos-timed-sudo` with `grant`, `revoke`,
`status`. Desktop: a visible warning dialog before grant, a remaining-
time notice, and an obvious revoke action. Headless: the same CLI; no
GUI required.

Expiry: systemd timer for 15m/1h; a boot unit removes an “until
reboot” grant. Log grants and revokes to `/var/log/marvinos/timed-sudo.log`.

Never make the timed grant an install default. Never reuse the
permanent extras file for a timed grant.

### 3.5 Firmware updates with fwupd

**Phase one. Decision: ship Debian `fwupd` on live and installed images.** Confirm
the exact Trixie package set at implementation time (`fwupd`, signed
UEFI helper if the archive splits it, and a desktop GUI package such
as `gnome-firmware` if it is present).

Desktop:

- Prefer the Debian GNOME firmware app if it exists in Trixie
- Otherwise a MarvinOS menu item that runs a small wrapper around
  `fwupdmgr get-devices` / `fwupdmgr refresh` / `fwupdmgr update`
- Put it in the Settings app folder, not the dock

Headless:

```bash
fwupdmgr get-devices
fwupdmgr refresh
fwupdmgr update
```

Network: LVFS metadata usually needs the vendor service. First install
must still finish offline. `fwupd` may be installed and idle. A check
or update is a day-2 action when the machine is online. Do not block
auto-setup on LVFS.

Secure Boot: UEFI capsule updates need the signed fwupd EFI helper and
may need a reboot. Do not mix this with the NVIDIA MOK password flow.
Document both screens separately.

NVIDIA: **do not** fold driver replacement into fwupd. AIFS
`marvinos-setup` still owns NVIDIA.

Offline plant: fwupd packages come from the Debian chroot, not from
the AIFS offline plant.

---

## 4. Firewall port table

Scope `lan` means the host’s local networks (RFC1918, IPv6 ULA /
link-local as implemented) — not “the whole internet”. Exact match
syntax is an implementation detail; the policy is LAN-only.

| Port | Proto | Direction | Default | When open | Notes |
|---|---|---|---|---|---|
| — | — | in | drop | always | Default-deny inbound |
| loopback | any | in/out | accept | always | Local stack, File API unix socket unaffected |
| established/related | any | in | accept | always | Replies to outbound |
| 67/68 | udp | in/out | accept | always | DHCP client |
| 53 | udp/tcp | out | accept | always | DNS |
| 123 | udp | out | accept | when used | NTP |
| ICMP / ICMPv6 ND | icmp | in/out | accept limited | always | Do not drop neighbor discovery |
| **8444** | tcp | in | **LAN accept, anybody** | always after install | Web Console; not fleet-only |
| **8443** | tcp | in | **LAN accept, anybody** | always after install | Peer gateway; not fleet-only |
| 22 | tcp | in | drop | SSH installed/enabled: SSH extra, headless, or later `allow ssh` | fail2ban required whenever 22 is open |
| *LAN-share* | tcp | in | drop | after AIFS/coordinator documents a port | Placeholder only. Do not guess a number |
| 11434 / 9000 / 8000 / 8765 | tcp | in | drop | never by default | Localhost services |

Live ISO: same table, except 8443/8444 stay closed (stack is not the
live product surface) and 22 stays closed.

AIFS LAN-share request path (no guessed port):

1. Coordinator / AIFS documents `name`, `port`, `proto`, `scope=lan`
2. Package or setup drops `/etc/marvinos/firewall.d/<name>.conf`
3. `marvinos-firewall reload` adds the LAN rule
4. ISO does not hard-code a future port in the default table

Until that file exists, the placeholder row stays closed.

---

## 5. cidata schema example

**Deferred past phase one.** Keep this schema for the later cidata slice.

Volume:

- GPT or raw disk with a FAT32 filesystem
- Label: `cidata`
- File: `marvinos-install.yaml` at the volume root
- Optional: `marvinos-install.sha256` of that YAML

Example (lab VM, passwords shown only because this is a private config
disk — treat the cidata volume as a secret):

```yaml
schema: marvinos-cidata-1
confirm_erase: true
target:
  # Required. One of: path, serial, or wwn. Path alone is refused if
  # the disk looks like the live USB/DVD.
  disk: /dev/vda
  min_size_gib: 15
hostname: marvin-lab
username: marvin
fullname: Marvin
password: "replace-with-lab-password"   # or password_locked: true
luks_passphrase: "replace-with-disk-passphrase"
timezone: America/New_York
keyboard:
  layout: us
  variant: ""
locale: en_US.UTF-8
profile: desktop          # desktop | headless
extras:
  ssh: true               # desktop e2e / lab reachability
  luks_wipe: false
  passwordless_sudo: false
reboot_when_done: true
```

Required keys:

- `schema`
- `confirm_erase: true`
- `target.disk` or `target.serial` or `target.wwn`
- `hostname`, `username`
- `password` **or** `password_locked: true`
- `luks_passphrase`
- `timezone`
- `keyboard.layout`
- `profile`
- `extras.ssh`, `extras.luks_wipe`, `extras.passwordless_sudo`

Headless in cidata still forces SSH + fail2ban, same as Calamares.

Invalid or incomplete YAML: do not erase anything; open interactive
Calamares or stop with a console error if `marvinos.cidata=strict`.

---

## 6. Dual-boot partition examples (Windows + MarvinOS, UEFI)

**Deferred past phase one.**

These are illustrations for the eventual Alongside implementation.
Published docs stay erase-disk until this path is proven.

### Before (typical Windows UEFI disk)

| # | Type | FS | Role |
|---|---|---|---|
| 1 | EFI System | FAT32 | Windows Boot Manager |
| 2 | Microsoft reserved | — | MSR |
| 3 | Basic data | NTFS/BitLocker | Windows |
| 4 | Recovery | NTFS | Windows recovery |
| — | Free space | — | Created by shrinking Windows |

### After Alongside (reuse ESP)

| # | Type | FS | Role |
|---|---|---|---|
| 1 | EFI System | FAT32 | Shared ESP: Windows + `EFI/MarvinOS` |
| 2 | Microsoft reserved | — | Unchanged |
| 3 | Basic data | NTFS/BitLocker | Windows, unchanged |
| 4 | Recovery | NTFS | Unchanged |
| 5 | Linux filesystem | ext4 | MarvinOS `/boot` (~1 GiB, unencrypted) |
| 6 | Linux LUKS | LUKS1 | MarvinOS `/` btrfs `@` + `@home` |

Firmware boot menu should still be able to start Windows Boot Manager
or MarvinOS. MarvinOS GRUB may list Windows via os-prober.

### After Alongside (new ESP only if reuse is impossible)

Same as above, plus a second FAT ESP for MarvinOS. Prefer not to do
this. Document firmware risk if it happens.

Do not put Windows and MarvinOS roots in one LUKS volume. Do not
encrypt `/boot`. Do not change the snapshot subvolume names.

---

## 7. Security notes

### SSH and fail2ban

- Desktop default: SSH off, port 22 closed
- Headless: SSH on, fail2ban on, port 22 LAN-only
- Desktop Extras `ssh`: same as headless for SSH/fail2ban/firewall
- Enabling SSH later must enable fail2ban and the LAN 22 rule together
- Disabling SSH must close 22 and may disable fail2ban, matching
  today’s profile script
- Live ISO: SSH closed

### Passwordless sudo

- Install extra remains permanent, off by default, testing-only
- Timed grant is a different file, visible, logged, and expiring
- Timed grant is never selected by cidata unless
  `extras.passwordless_sudo` is explicitly true — and even then that
  is the permanent testing extra, not the day-2 timer
- Headless timed grant is CLI-only

### Unattended erase

- Refuse unless `confirm_erase: true`
- Refuse unless the target disk is named by path, serial, or WWN
- Refuse if the target is the live medium or the cidata volume
- Refuse if more than one disk matches
- Refuse if the disk is smaller than `min_size_gib` / `requiredStorage`
- Never unattended-install because a cidata label merely exists
- Log the chosen disk identity before the first write
- cidata FAT holds passphrases in the clear; docs must say to detach
  and destroy that config disk after install

### Firewall posture

- Default-deny inbound is not a claim that MarvinOS is safe on the
  public internet
- LAN allow for 8443/8444 keeps fleets and the Web Console working for
  anybody on the local network
- SSH 22 is open only when SSH is installed
- Every other inbound port stays denied
- No phase-one control opens a port to the world

---

## 8. Offline / Secure Boot / NVIDIA / three-reboot impact

| Slice | Offline first boot | Secure Boot / MOK | NVIDIA | Three reboots |
|---|---|---|---|---|
| Firewall | nftables is local; no network needed | None | None | Enable before or during first boot; must not block auto-setup |
| fwupd | Packages present; no LVFS required to finish setup | Capsule updates are a later reboot path; keep NVIDIA MOK screen separate | fwupd must not replace the NVIDIA driver | No extra setup reboot |
| Timed sudo | Local sudoers/timer | None | None | None |
| cidata | Config disk is local; installer uses the ISO plant | MOK password still shown; human Enter still required | Unchanged auto-setup after install | Same three reboots after the unattended install reboot |
| Dual-boot | Same offline plant | Same MOK path | Same | Same, after Calamares |

Keep the install media inserted through setup, as today.

cidata and dual-boot still need the live medium for the squashfs and
offline plant. Neither path may require the network to finish install
or first-boot setup.

---

## 9. Test plan

Do not run these tests as part of writing this plan.

### Live ISO (no install)

- nftables active; inbound default drop
- Live 22 closed; live 8443/8444 closed
- DHCP still works
- fwupd packages present; `fwupdmgr get-devices` runs without LVFS
- Rescue still starts; Calamares still autostarts when no valid cidata
- Invalid cidata does not erase a disk

### VM erase install (automated default)

Keep erase-disk + LUKS + wipe unchecked for routine e2e.

After firewall:

- Desktop without SSH: 22 closed; 8444/8443 reachable on the LAN;
  `e2e-verify-guest.sh` needs a documented reachability path (SSH extra
  remains the current path)
- Desktop with Extras SSH: 22 open on LAN, fail2ban active
- Headless: SSH + fail2ban + LAN 22
- Existing A–H health checks still pass
- Offline setup still completes with no LVFS and no apt

After fwupd / timed sudo:

- `fwupd` installed; first boot did not wait on the network
- Timed grant: 15m expires; reboot clears an until-reboot grant;
  permanent extras file unchanged
- Install without the extras checkbox has neither sudoers file

### Dual-boot disk

**Deferred past phase one.**

Needs a UEFI disk with another EFI OS (or a stand-in Windows-like ESP +
NTFS) and free space.

- Alongside offered; Erase remains the pre-selected default
- Manual still hidden
- Resulting layout: shared or existing ESP, plain `/boot`, LUKS btrfs
  `@`/`@home`
- Other OS still boots
- MarvinOS GRUB lists the other OS when os-prober can see it
- BitLocker / Fast Startup warning shown before shrink/install
- Rescue unlocks the MarvinOS LUKS volume
- Snapshot create/restore still uses the same AIFS procedure
- Shared-ESP restore does not destroy the other OS loader (AIFS
  contract; see §11)

### cidata

**Deferred past phase one.**

- Valid cidata + confirm + target disk → no Calamares window → same
  layout → three-reboot setup → login
- Missing `confirm_erase` → no writes
- Target = live medium → refuse
- Headless cidata forces SSH + fail2ban + LAN 22
- Secure Boot GPU VM still shows MOK password `MarvinOS`
- Offline: unplug/block WAN; install and setup still finish

### Asserts to add later (AGENTS.md + `e2e-verify-guest.sh`)

Firewall slice:

```bash
systemctl is-active nftables
# default input policy drop
# LAN rules present for tcp dport 8444 and 8443
# tcp dport 22 closed unless ssh enabled
# if ssh enabled: fail2ban active
```

fwupd slice:

```bash
dpkg-query -W fwupd
command -v fwupdmgr
```

Timed sudo slice:

```bash
test ! -e /etc/sudoers.d/marvinos-timed-sudo   # default install
# after grant: file present, visudo -cf ok, expiry marker present
```

cidata / dual-boot: layout asserts already implied by LUKS + `@`/`@home`
+ plain `/boot`; add `findmnt` / `lsblk` checks for ESP reuse on
dual-boot guests.

Keep `AGENTS.md` health checks and `e2e-verify-guest.sh` in sync when
those asserts land.

---

## 10. Suggested implementation order

Phase one:

1. **Firewall** — image policy; default-deny; 8443/8444 open to anybody
   on the LAN; SSH 22 open when SSH is installed; every other inbound
   port denied
2. **fwupd** — image policy; packages + menu/CLI; no Calamares change
3. **Timed sudo** — small helper; does not change install defaults

Deferred:

4. **cidata**
5. **Dual-boot**
6. **Factory reset**

After each slice that changes the live ISO or installer: clean rebuild
when the owner asks.

First implementation slice: **nftables default-deny**, LAN 8443/8444
open to anybody, SSH open when installed, e2e still able to use Extras
SSH.

---

## 11. AIFS / umbrella handoff

### AIFS must keep stable

- Web Console port **8444** (`MARVINOS_WEB_PORT`)
- Peer gateway port **8443** (`MARVINOS_PEER_PORT`)
- Local-only binds for Ollama, Whisper, TTS, desktop agent
- Snapshot layout `@` + `@home` and `marvinos-snapshot-rescue`
- NVIDIA setup ownership (not fwupd)

### AIFS questions / later work

- When LAN-share exists, publish the port and drop
  `/etc/marvinos/firewall.d/<name>.conf` (or ask ISO for the exact
  drop-in format once the helper exists)
- Dual-boot rescue: pick the MarvinOS LUKS+btrfs disk when BitLocker
  or other LUKS volumes are present
- Shared ESP restore: today’s engine archives and extracts the whole
  ESP. On a reused Windows ESP that can replace or rewind
  `EFI/Microsoft`. Dual-boot cannot ship until restore preserves other
  OS loaders, or the snapshot contract archives only MarvinOS EFI paths
- Optional: later AIFS CLI may call `marvinos-timed-sudo`; not required
  for v1
- Known rescue leftover (already noted earlier): restoring the same
  snapshot id can fail if `@.marvinos-prerestore-*` remains
- Restage the ISO `.deb` only if AIFS publishes a package this image
  must carry

### Umbrella should mention, after the work is published

- Home/lab firewall: default-deny; LAN Web Console 8444 and LAN peer
  8443 open to anybody; every other unexpected inbound port denied
- SSH 22 open when SSH is installed; otherwise denied. Desktop default
  remains SSH off. Headless SSH stays behind fail2ban
- Erase-disk remains the published install default; dual-boot and
  cidata are deferred
- Firmware checks are optional and need the network; first install does
  not
- Public docs: no lab host names, private IPs, or build-machine paths

ISO will not edit AIFS sources. Defects found during later
implementation get an `../MarvinOS-AIFS/AGENTS.md` note.

---

## 12. Open questions for the project owner

1. LAN match: RFC1918/ULA only, or “same L2 subnet as the active
   interface” even when that subnet is public?
2. Should IPv6 global addresses ever receive 8443/8444, or LAN/ULA
   only?
3. Raise `requiredStorage` above 15 GiB before dual-boot, given the
   offline model plant?
4. cidata passwords: allow plaintext on the FAT volume for lab use, or
   require a hash / one-time secret?
5. If the existing ESP is smaller than MarvinOS shim+GRUB needs, create
   a second ESP or refuse Alongside?
6. Should desktop users get a GUI firewall panel in v1, or CLI plus
   docs only?
7. Live ISO: confirm live SSH stays closed even though
   `openssh-server` is in the image.
8. Dual-boot Windows shrink: should Calamares offer resize, or only
   install into already-free space?
9. Timed sudo: may a non-admin desktop user request a grant, or only
   an existing sudoer after typing the password once?
10. fwupd GUI: wait for Debian `gnome-firmware`, or ship a MarvinOS
    wrapper from the first fwupd slice?

Phase one may proceed with the safer defaults: LAN/ULA only for open
ports, CLI firewall first, live SSH closed, timed sudo only after a
password prompt, and `fwupdmgr` plus a simple desktop wrapper if the
GNOME app is missing. cidata and dual-boot questions wait until those
slices are scheduled. Keep `requiredStorage: 15`.
