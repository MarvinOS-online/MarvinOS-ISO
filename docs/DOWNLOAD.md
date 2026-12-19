# Download the MarvinOS ISO

This is the first stable MarvinOS ISO release.

| | |
|---|---|
| **Release** | MarvinOS 0.1 stable |
| **File** | `MarvinOS-0.1-trixie-amd64-20261219-151941.iso` |
| **Size** | 19729788928 bytes (~19 GiB) |
| **SHA256** | `ed131644fe86a076789412793f80c2dadf87fe30b5a2f066d02fef4f806e2469` |
| **AIFS package** | `marvinos-desktop` `2026.12.19.0956` |

The whole image is not stored in git. Download it by BitTorrent, or download the
split parts from the GitHub stable release and reassemble them.

## BitTorrent

The public copy is seeded from **johnvm**. Keep johnvm online while you want the
torrent available. Internet peers need **TCP/UDP 51413** forwarded to
`10.9.0.185`.

**ISO `.torrent`:**
[docs/torrents/MarvinOS-0.1-trixie-amd64-20261219-151941.iso.torrent](https://github.com/MarvinOS-online/MarvinOS-ISO/raw/main/docs/torrents/MarvinOS-0.1-trixie-amd64-20261219-151941.iso.torrent)

Repo copy:
[`docs/torrents/MarvinOS-0.1-trixie-amd64-20261219-151941.iso.torrent`](torrents/MarvinOS-0.1-trixie-amd64-20261219-151941.iso.torrent)

**ISO magnet:** [magnet:?xt=urn:btih:2a3905a45695cac2dffb11938ca11c1d1e0ae118&dn=MarvinOS-0.1-trixie-amd64-20261219-151941.iso&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce&tr=udp%3A%2F%2Fopen.tracker.cl%3A1337%2Fannounce&tr=udp%3A%2F%2Ftracker.openbittorrent.com%3A6969%2Fannounce](https://marvinos-online.github.io/MarvinOS-ISO/open-iso-magnet.html)

**SHA256SUMS `.torrent`:**
[docs/torrents/SHA256SUMS.torrent](https://github.com/MarvinOS-online/MarvinOS-ISO/raw/main/docs/torrents/SHA256SUMS.torrent)

Repo copy: [`docs/torrents/SHA256SUMS.torrent`](torrents/SHA256SUMS.torrent)

**SHA256SUMS magnet:**

```text
magnet:?xt=urn:btih:571c63265b9693f64e66de1c7ec0e24bbcf62e77&dn=SHA256SUMS&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337%2Fannounce&tr=udp%3A%2F%2Fopen.tracker.cl%3A1337%2Fannounce&tr=udp%3A%2F%2Ftracker.openbittorrent.com%3A6969%2Fannounce
```

Info hash (ISO): `2a3905a45695cac2dffb11938ca11c1d1e0ae118`

Trackers:

- `udp://tracker.opentrackr.org:1337/announce`
- `udp://open.tracker.cl:1337/announce`
- `udp://tracker.openbittorrent.com:6969/announce`

Verify after the torrent finishes:

```bash
sha256sum MarvinOS-0.1-trixie-amd64-20261219-151941.iso
# expect: ed131644fe86a076789412793f80c2dadf87fe30b5a2f066d02fef4f806e2469
```

Or download `SHA256SUMS` from the swarm and run `sha256sum -c SHA256SUMS`.

## GitHub stable release

GitHub release assets are capped at 2 GiB, so the stable release publishes this
same ISO as numbered parts.

Release page:
https://github.com/MarvinOS-online/MarvinOS-ISO/releases/tag/stable

Download every `MarvinOS-latest.iso.part*` file and `SHA256SUMS` from:
https://github.com/MarvinOS-online/MarvinOS-ISO/releases/download/stable/

Then reassemble and verify:

```bash
cat MarvinOS-latest.iso.part* > MarvinOS-latest.iso
sha256sum -c SHA256SUMS
# expect: MarvinOS-latest.iso: OK
```

The release `SHA256SUMS` names the reassembled file `MarvinOS-latest.iso`.
That file is the same image as
`MarvinOS-0.1-trixie-amd64-20261219-151941.iso`.

## Local build parts

A local `./build.sh iso` also writes parts smaller than 2 GiB into
[`iso-parts/`](../iso-parts/). Those part files stay on the build machine.
The repo keeps the assemble scripts:

```bash
cd iso-parts
./assemble-marvinos-iso.sh
```

```powershell
cd iso-parts
powershell -ExecutionPolicy Bypass -File .\assemble-marvinos-iso.ps1
```

Both scripts check the MD5 of every part and of the reassembled ISO.

## Lab copies

| Location | Path |
|---|---|
| Build tree | `out/MarvinOS-*.iso` / `out/MarvinOS-latest.iso` |
| Proxmox | `/var/lib/vz/template/iso/MarvinOS-latest.iso` |
| johnvm data | `/home/loki/torrent-share/` |
| johnvm torrents | `/home/loki/torrents/` |
