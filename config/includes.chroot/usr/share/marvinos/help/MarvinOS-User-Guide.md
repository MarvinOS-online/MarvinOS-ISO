# MarvinOS User Guide

This guide is the everyday help for MarvinOS. The installed copy lives in
`/home/MarvinOS-<volume-uuid>/`, where `<volume-uuid>` is the filesystem UUID of
the volume that holds `/home`. That directory is world-readable, and MarvinOS
indexes files under `/home`, so Chat and Files can answer questions from this
document after indexing finishes.

Ask Chat things such as “What does Marvin stand for?”, “How do I unlock MarvinOS?”,
“What is the MOK password?”, “Where is the Web Console?”, or “How do I join a fleet?”

Install steps with screenshots: [Install MarvinOS](Install-MarvinOS.md).
Fleet join steps with screenshots: [Join a MarvinOS fleet](Join-MarvinOS-Fleet.md).

## What MarvinOS is

**Marvin** in MarvinOS stands for **Machine-Assisted Response, Virtual Intelligence Neural-Network**.

- **M**achine
- **A**ssisted
- **R**esponse
- **V**irtual
- **I**ntelligence
- **N**eural-Network

MarvinOS is a Debian-based system with a local AI stack. It can:

- Run language models on this machine (Ollama), without sending your files to a cloud service
- Index files you can read under `/home`
- Search those files by name, contents, and meaning (RAG)
- Answer questions about indexed files in MarvinOS Chat
- Transcribe speech (Whisper) and speak answers (Piper, with espeak-ng fallback)
- Use an NVIDIA GPU when one is available
- Share GPU work with other MarvinOS machines on your LAN (peers / fleet)

MarvinOS is intended for home and lab use. Do not expose it to the public internet.

MarvinOS-authored software is licensed under the GNU Affero General Public License v3.
A separate AS-IS notice covers hardware and software risk, including disk encryption,
driver replacement, and data loss. Third-party components keep their own licenses.

## Hardware

Full / provider mode (this machine runs the models):

- NVIDIA GPU with **12 GiB VRAM or more** is the supported baseline
- **6 CPU cores** recommended
- **1080p** display is kinder to VRAM than 4K when the same GPU also drives the desktop
- 8 GiB VRAM is too tight for desktop + models + indexing on one card

Thin client mode: a machine without a suitable GPU. It pairs to a full provider
and uses that provider’s models. Setup chooses thin mode automatically when CUDA
or VRAM is insufficient.

## Install from the MarvinOS ISO

1. Download the first stable ISO and check its SHA256. Torrent, magnet, and
   GitHub split parts: [DOWNLOAD.md](https://github.com/MarvinOS-online/MarvinOS-ISO/blob/main/docs/DOWNLOAD.md).
2. Write it to a USB stick or attach it as a VM DVD.
3. Boot the installer. On the MarvinOS GRUB menu, choose **MarvinOS Installer** and press Enter.
   To restore a snapshot, choose **MarvinOS Rescue** instead. Rescue asks for the disk passphrase, lists snapshots, and restores the one you select.
4. Complete Calamares:
   - Language, location, and keyboard
   - License page: read AGPLv3, the AS-IS notice, and NVIDIA / CUDA texts, then check the one accept box
   - Partitions: default is erase disk, plain `/boot`, LUKS-encrypted Btrfs `/`
   - Users: login name, password, optional root password
   - Extras: desktop or headless, optional SSH, optional disk wipe, optional passwordless sudo
5. Install, then reboot when Calamares asks.

### Disk layout and encryption

Default installed layout:

- `/boot/efi` — EFI system partition
- `/boot` — plain ext4 (about 1 GiB), not encrypted, so GRUB can start without a pre-boot passphrase
- `/` — Btrfs inside LUKS

Encryption is on by default. After install, every boot asks for the disk passphrase
before the login screen. Use the passphrase you set on the Partitions page.

**Random-wipe disk before encrypt** is on the Extras page. It overwrites the disk
with random data first. That is slow and destructive. Default: on when Encrypt is
selected, off when the disk is not encrypted. You can still change the checkbox.

### Extras page

| Choice | Default | What it does |
|---|---|---|
| Full Graphical Desktop | on | GNOME, Snap, Flatpak/Flathub, GNOME Accessories, Chromium, non-free firmware |
| Headless | off | No GNOME. Console and SSH only. Forces OpenSSH and fail2ban |
| OpenSSH server (+ fail2ban) | off on desktop | Remote login on the LAN. Always on for headless |
| Random-wipe before encrypt | follows Encrypt | Slow overwrite before LUKS |
| Passwordless sudo | off | Insecure; testing only. This is not the later timed grant |

### Keep the install media inserted

Leave the DVD or USB plugged in through the setup reboots. Offline NVIDIA drivers,
Ollama models, and voices are copied from that media. You can remove it when the
login screen appears and the console says setup is complete.

## First boot: three reboots before login

Calamares installs Debian, GNOME, and the MarvinOS package. It does **not** finish
GPU drivers, models, or the AI stack. That happens unattended after install:

1. **Installer boot** — live ISO and Calamares write the system to disk.
2. **First reboot** — installed system starts. Login stays hidden. MarvinOS installs
   or replaces the NVIDIA driver if needed, then reboots again.
3. **Second reboot** — stack, models, indexing services. Then one more reboot.
4. **Third reboot** — setup is complete. The login screen appears.

Progress is on the splash and console. Logs:

- `/var/log/marvinos-auto-setup.log`
- `/var/log/marvinos-auto-setup-detail.log`

When setup finished you should have `/var/lib/marvinos/setup-completed`.

Skip auto-setup on a later boot:

```bash
sudo touch /var/lib/marvinos/skip-auto-setup
```

or boot with kernel argument `marvinos.skip_auto_setup=1`.

Repair setup:

- Desktop launcher **Finish MarvinOS Setup**
- or `sudo marvinos-setup`

Thin client repair: `sudo MARVINOS_MODE=thin marvinos-setup`

Skip NVIDIA driver changes: `sudo MARVINOS_FORCE_DEVICE=cpu marvinos-setup`

## NVIDIA driver, CUDA, and Secure Boot

`marvinos-setup` may install or replace the NVIDIA driver so models can use the GPU.
That can blacklist Nouveau, install NVIDIA’s driver, and require a reboot.

Before changing the driver, setup saves a snapshot under
`/var/lib/marvinos/nvidia-driver-backup/`. Put the old driver back with:

```bash
sudo marvinos-restore-nvidia-driver
```

Then reboot.

A GPU host should finish as a full provider when the NVIDIA driver works. If
`nvidia-smi` fails on a machine that has an NVIDIA GPU, setup should stop with an
error. It should not quietly finish as a thin client.

### Secure Boot and the MOK password

If Secure Boot is on and the machine has an NVIDIA GPU, setup clears the screen
after the driver install and shows an 80-column text page:

```text
MokManager password: MarvinOS
```

Write that password down, then press Enter to reboot. Machines without Secure
Boot skip this page and reboot on their own.

On the blue **MOK Manager** screen:

1. Choose **Enroll MOK**
2. **Continue**
3. **Yes**
4. Enter the password **`MarvinOS`**

The password is case-sensitive. If you miss the blue screen, the unsigned
driver may not load and GPU setup can fail.

## Everyday login

1. Power on.
2. Enter the LUKS disk passphrase if encryption was used.
3. Log in at GDM with your user name and password.

On the desktop you should see:

- **MarvinOS Chat** (`marvinos-chat`)
- **MarvinOS Files** (`marvinos-files`)
- Chromium and the usual GNOME apps on a full desktop install

This guide is installed at `/home/MarvinOS-<volume-uuid>/MarvinOS-User-Guide.md`.

## MarvinOS Chat

Chat searches your indexed files and can answer from them.

- Type a question in **Ask your files**, then press **Ask**
- **Search** finds matching files
- Scope: **This machine** or **All fleet hosts**
- **Rank** reorders search hits
- **Search again** runs a fresh search for a follow-up question
- **Clear context** drops the files currently feeding the answer
- Result cards show path, summary, and **Open on host**
- **Speak** reads the answer aloud
- **Voice** records a spoken question; **Search** after Voice runs a spoken search

While Ask is working, Chat plays a working sound and stops it when the answer is ready.
Change that under the menu **Sound effects…**. Default volume is 75%.

### Wake word / always listen

Default wake word is this computer’s hostname at first run (for example `marvin`
or `office-pc`). It does not change later if you rename the host.

- Turn on **Listen for wake word**
- Say the wake word, wait for the beep, then speak the question
- **Train voice…** enrolls your pronunciation
- **Hear once** plays a test prompt
- Change the phrase in Chat or under **Connection…**

If Chat stops responding to its name, check that **Listen for wake word** is on,
the microphone is the one you are using, and nothing else has exclusive access
to the mic.

## MarvinOS Files

Files is the full file browser for the same index: search, Ask, duplicates,
drive health, and indexing controls.

Useful menu items:

- **Directory setup…** — folders to exclude from indexing; also shows large vision queues
- **Connection…** — File API, Whisper, speech, extra Ollama servers, wake word, peers / GPUs
- **Voice…** — speech settings
- **Failed queue…** — files that failed to index
- **Ops insights…** and **Drive health…** — admin status
- **Rebuild filesystem index**, **Rebuild RAG embeddings**, **Rebuild both**
- **Find duplicates**

Indexing scans `/home`. Hidden folders such as `.cache` and `.local` are skipped,
along with `.git`, virtualenvs, and `MarvinOS_Data`. Chat can only show files
your user account can read.

The progress line counts **files**, not internal jobs: waiting, processed, total
in the index, and RAG embeddings still running on the GPU.

## Web Console

After setup, open:

```text
https://<this-host>:8444/
```

Log in with your Linux user name and password (PAM). The certificate is local,
so the browser will warn until you accept it.

Port **8443** is the peer gateway used when another MarvinOS machine joins this
one. It is not the Web Console.

## Search, Ask, and this help file

For Chat to answer questions about MarvinOS itself:

1. This guide must stay under `/home`, normally `/home/MarvinOS-<volume-uuid>/MarvinOS-User-Guide.md`
2. The directory must be world-traversable (`755`) and the file world-readable (`644`)
3. The filesystem indexer and RAG indexer must be running
4. Wait until the file appears in Search

Then ask Chat, for example: “How do I enroll the MOK key on MarvinOS?”

If answers ignore this guide, open Files, confirm indexing is progressing, and
search for `MarvinOS-User-Guide`. Rebuild RAG embeddings only if the file is
indexed but Ask still cannot use it.

## Thin clients, fleets, and extra GPUs

A **fleet** is the current way to put several MarvinOS machines together.
The thick host creates the fleet; thin hosts join it. Follow
[Join a MarvinOS fleet](Join-MarvinOS-Fleet.md).

On the **full provider**:

```bash
sudo marvinos-peer fleet init --name <provider-name> --host <provider-lan-ip>
sudo marvinos-peer fleet invite --name <client-name> --role thin --host <provider-lan-ip>
```

On a **thin client**, paste the join line printed by invite:

```bash
sudo marvinos-peer fleet join https://<provider>:8443 --code <CODE> --role thin --fingerprint <SHA256>
```

Then confirm with `sudo marvinos-peer fleet status` on every machine.
In Files or Chat, set search scope to **All fleet hosts** to find files on
the other members.

Use **Connection…** in Files or Chat to add extra Ollama servers and assign
roles (text, RAG, vision) to local GPUs.

A thin client without a fleet provider cannot run local Ask/RAG against
localhost models. Join a fleet first.

## Updates

Installed systems upgrade the MarvinOS package from the AIFS apt repository:

```bash
sudo apt update
sudo apt upgrade
```

The apt source is `/etc/apt/sources.list.d/marvinos-aifs.list`.

A normal package upgrade restarts the stack. Run `sudo marvinos-setup` again only
when release notes or setup itself say the host configuration must be rebuilt
(driver, models, or units). Setup can change the NVIDIA driver, so treat that
command as a maintenance step, not a casual refresh.

## Headless systems

A headless install has no GNOME, Chat, or Files. Use the console or SSH.
Setup still runs before login. Check:

```bash
systemctl status marvinos.target
curl --unix-socket /run/marvinos/file-api.sock http://localhost/health
```

SSH is enabled automatically on headless. fail2ban is enabled with it.

## Firewall, firmware, and timed sudo

MarvinOS is a home or lab system. After install the host firewall drops
unexpected inbound traffic. The Web Console on port **8444** and the peer
gateway on port **8443** stay reachable for anybody on the local network.
SSH on port **22** is open on the local network only when SSH is installed.
Do not publish these ports on the public internet. Opening SSH does not make
MarvinOS an internet server.

Desktop:

- Settings folder → **MarvinOS Firewall** to see status, enable SSH, or restore defaults
- Settings folder → **Firmware** or **MarvinOS Firmware** to check BIOS, SSD, and device firmware
- Settings folder → **MarvinOS Timed Sudo** for a temporary passwordless grant

Headless or SSH:

```bash
sudo marvinos-firewall status
sudo marvinos-firewall allow ssh
sudo marvinos-firewall deny ssh
fwupdmgr get-devices
sudo marvinos-timed-sudo status
sudo marvinos-timed-sudo grant 15m
sudo marvinos-timed-sudo revoke
```

Firmware checks and updates need the network. First install does not wait for
firmware metadata. Firmware updates are separate from the NVIDIA driver and
from the MokManager enrollment screen.

Timed passwordless sudo is off after install. A grant lasts 15 minutes, 1 hour,
or until reboot. It asks for the administrator password first, logs the grant,
and can be revoked. The install-time passwordless sudo checkbox is a different,
permanent testing extra.

## Compressed RAM swap (zram)

MarvinOS enables `zramswap` so memory pressure uses compressed RAM swap instead
of immediately thrashing the disk. You do not need to configure this for normal use.

## Useful checks

```bash
# Stack
systemctl status marvinos.target
systemctl --failed 'marvinos*' 'ollama*'

# File API
curl --unix-socket /run/marvinos/file-api.sock http://localhost/health

# Models
curl -sS http://127.0.0.1:11434/api/tags

# GPU
nvidia-smi

# Mode: full or thin
grep MARVINOS_MODE /etc/marvinos/system.env

# Setup finished?
test -f /var/lib/marvinos/setup-completed && echo setup-completed
```

Health should report `"status":"ok"` with Ollama and Qdrant ready.

## Troubleshooting

**Login never appears after install.**  
Setup is still running or failed. Read `/var/log/marvinos-auto-setup.log`. Keep
the install media inserted until the third reboot.

**Stuck on first reboot / NVIDIA.**  
Watch the console. Secure Boot needs MOK enrollment with password `MarvinOS`.
Do not remove the installer USB while the driver is still installing.

**GPU machine came up without CUDA / as a thin client.**  
That is a failed driver install. Check `nvidia-smi`. Repair with
`sudo marvinos-setup`. Do not leave a GPU provider in thin mode.

**Chat says connection refused or Ask fails.**  
Confirm `systemctl is-active marvinos.target ollama`. On a thin client, confirm
the peer join. Then retry.

**Search cannot find a file I know exists.**  
The file must be under `/home`, readable by you, not in an excluded folder, and
already indexed. Check Directory setup exclusions. New files appear after the
indexer processes them.

**Chat cannot answer questions about MarvinOS.**  
Confirm `/home/MarvinOS-<volume-uuid>/MarvinOS-User-Guide.md` exists and is
readable, then search for `MarvinOS User Guide`. If the file is missing, run
`sudo marvinos-plant-user-help` and wait for indexing.

**Forgot the disk passphrase.**  
LUKS cannot be unlocked without the passphrase or a backup key. There is no
reset from the login screen.

**The installed system will not boot, or you need an earlier snapshot.**  
Boot the MarvinOS USB or DVD, choose **MarvinOS Rescue**, unlock the disk, pick
a snapshot, and restore it. Then reboot. Snapshots can also be restored from
MarvinOS Files on a system that still boots.

**Forgot the login password.**  
Use another admin account, or boot recovery media. Disk encryption still has to
be unlocked first.

**Display failed after a driver change.**  
Use SSH or a text console (`Ctrl+Alt+F3`). Restore the previous driver with
`sudo marvinos-restore-nvidia-driver` and reboot.

**Need to re-run setup.**  
Desktop: **Finish MarvinOS Setup**. Any profile: `sudo marvinos-setup`.

## Uninstall

```bash
sudo apt remove marvinos-desktop
# or, to drop configuration too:
sudo apt purge marvinos-desktop
```

If setup replaced the NVIDIA driver, uninstall tries to restore the snapshot,
then you should reboot. You can restore without uninstalling:

```bash
sudo marvinos-restore-nvidia-driver
```

## Frequently asked questions

**What does Marvin stand for in MarvinOS?**  
Machine-Assisted Response, Virtual Intelligence Neural-Network.

**What is the MOK password on MarvinOS?**  
`MarvinOS`. On a Secure Boot machine with an NVIDIA GPU, setup shows that password on a text screen. Press Enter to reboot, then on the blue screen choose Enroll MOK, Continue, Yes, and type `MarvinOS`.

**When can I remove the install USB?**  
When the login screen appears after the third reboot, and the console says it is safe to remove the install media.

**Where is the MarvinOS Web Console?**  
`https://<this-host>:8444/`

**What port do peers use?**  
`8443`, the peer gateway.

**What is the default wake word?**  
The hostname at first run of Chat, unless you changed it.

**Where is the MarvinOS user guide?**  
`/home/MarvinOS-<volume-uuid>/MarvinOS-User-Guide.md`

**Does MarvinOS send my files to the cloud?**  
No. Indexing, search, and Ask run on your machines and paired peers.

**How do I make Chat answer questions about MarvinOS?**  
Keep this guide in `/home/MarvinOS-<volume-uuid>/`, let indexing finish, then ask Chat.

**Is passwordless sudo recommended?**  
No. The Extras checkbox is a permanent testing option. A later timed grant is
also insecure and expires or can be revoked.

**Is the firewall a public-server setting?**  
No. MarvinOS is for a home or lab network. Ports 8443 and 8444 stay on the LAN.

**Is disk encryption on by default?**  
Yes. Root is LUKS + Btrfs. `/boot` stays unencrypted.

## More information

- Install: [Install MarvinOS](Install-MarvinOS.md)
- Fleet: [Join a MarvinOS fleet](Join-MarvinOS-Fleet.md)
- ISO download: [DOWNLOAD.md](https://github.com/MarvinOS-online/MarvinOS-ISO/blob/main/docs/DOWNLOAD.md)
- Product map: https://github.com/MarvinOS-online/MarvinOS
- Application and apt updates: https://github.com/MarvinOS-online/MarvinOS-AIFS
- ISO installer: https://github.com/MarvinOS-online/MarvinOS-ISO
- License: AGPLv3 (`LICENSE`)
- Risk notice: AS-IS (`AS-IS.txt`)
