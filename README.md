# MarvinOS ISO

Debian Trixie **live-build + Calamares** installer for MarvinOS. Preinstalls the
[`marvinos-desktop`](https://github.com/MarvinOS-online/MarvinOS-AIFS) package
and stages an offline asset plant for first-boot setup.

## Download the ISO

This is the first stable release: **MarvinOS 0.1**. Full download steps,
SHA256, torrent files, and the GitHub split parts:
**[docs/DOWNLOAD.md](docs/DOWNLOAD.md)**.

| | |
|---|---|
| **ISO** | `MarvinOS-0.1-trixie-amd64-20261219-151941.iso` |
| **SHA256** | `ed131644fe86a076789412793f80c2dadf87fe30b5a2f066d02fef4f806e2469` |
| **`.torrent`** | [download](https://github.com/MarvinOS-online/MarvinOS-ISO/raw/main/docs/torrents/MarvinOS-0.1-trixie-amd64-20261219-151941.iso.torrent) · [`docs/torrents/…151941.iso.torrent`](docs/torrents/MarvinOS-0.1-trixie-amd64-20261219-151941.iso.torrent) |
| **GitHub stable release** | https://github.com/MarvinOS-online/MarvinOS-ISO/releases/tag/stable |

**Magnet:** [magnet:?xt=urn:btih:2a3905a45695cac2dffb11938ca11c1d1e0ae118&dn=MarvinOS-0.1-trixie-amd64-20261219-151941.iso&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce&tr=udp%3A%2F%2Fopen.tracker.cl%3A1337%2Fannounce&tr=udp%3A%2F%2Ftracker.openbittorrent.com%3A6969%2Fannounce](https://marvinos-online.github.io/MarvinOS-ISO/open-iso-magnet.html)

After the download finishes:

```bash
sha256sum -c SHA256SUMS
# or:
echo 'ed131644fe86a076789412793f80c2dadf87fe30b5a2f066d02fef4f806e2469  MarvinOS-0.1-trixie-amd64-20261219-151941.iso' | sha256sum -c
```

`SHA256SUMS` is also seeded
([torrent](https://github.com/MarvinOS-online/MarvinOS-ISO/raw/main/docs/torrents/SHA256SUMS.torrent)).
johnvm must stay online to seed. Internet peers need TCP/UDP **51413** forwarded
to `10.9.0.185`.

The whole image is **gitignored** (this ISO is ~19 GB). The GitHub stable
release publishes the same image as parts under 2 GiB:
https://github.com/MarvinOS-online/MarvinOS-ISO/releases/download/stable/

```bash
cat MarvinOS-latest.iso.part* > MarvinOS-latest.iso
sha256sum -c SHA256SUMS
```

**Product map / pins:** [MarvinOS-online/MarvinOS](https://github.com/MarvinOS-online/MarvinOS)  
**Stack + apt updates:** [MarvinOS-online/MarvinOS-AIFS](https://github.com/MarvinOS-online/MarvinOS-AIFS)  
  → `https://marvinos-online.github.io/MarvinOS-AIFS/`

Agent notes: [AGENTS.md](AGENTS.md).

## Install and join a fleet

Followable docs with screenshots:

- [Install MarvinOS](docs/user/Install-MarvinOS.md)
- [Join a MarvinOS fleet](docs/user/Join-MarvinOS-Fleet.md)
- [MarvinOS User Guide](docs/user/MarvinOS-User-Guide.md)

## Where else is the ISO?

| Location | Path |
|---|---|
| **After build (this tree)** | `out/MarvinOS-*.iso` — also `out/MarvinOS-latest.iso` → current stamped file |
| **Proxmox ISO store (lab upload)** | `/var/lib/vz/template/iso/MarvinOS-latest.iso` (`MARVINOS_ISO_SCP_TARGET`, default `root@10.9.0.54:…`) |
| **johnvm torrent share** | `/home/loki/torrent-share/` |

```bash
./build.sh clean && ./build.sh iso   # writes out/ and scps to Proxmox
./scripts/publish-iso-torrent-share.sh   # seed the new ISO from johnvm
ls -lh out/MarvinOS-*.iso
```

## Branches

| Branch | Purpose |
|---|---|
| `main` | Stable installer train |
| `daily-builds` | Rolling / experimental builds |

After a successful ISO build, and after every push to `main` or `master`,
publish/seed the ISO on the johnvm torrent share (see
`.cursor/skills/marvinos-torrent-iso-publish/SKILL.md`).

## Offline plant (not in git)

`vendor/offline/` and `config/includes.binary/marvinos-offline/` are **gitignored**
(~17 GB). Stage locally:

```bash
MARVINOS_OFFLINE_FORCE=1 ./scripts/stage-offline-bundle.sh
```

Ollama must be a **full runtime** (`lib/ollama/llama-server` and/or
`ollama-linux-amd64.tar.zst`) — see umbrella `RELEASES.md` schema
`ollama-full-runtime-1`.

## Build

See `scripts/prepare-installer.sh` / `build.sh` and `config.env`
(`MARVINOS_AIFS_RELEASE_TAG` pin).
