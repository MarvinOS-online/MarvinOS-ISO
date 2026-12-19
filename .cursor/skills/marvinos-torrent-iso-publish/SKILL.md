---
name: marvinos-torrent-iso-publish
description: >-
  Publish and seed the MarvinOS ISO on the johnvm BitTorrent share. Use after
  every successful ISO build, after pushing this repo to main or master, and
  whenever the user asks to share or publish the ISO / torrent / magnet / johnvm.
---

# MarvinOS BitTorrent ISO publish

The completed ISO is seeded from johnvm. Tor hidden-service sharing is retired.

| | |
|---|---|
| Hostname | `johnvm` |
| IP | `10.9.0.185` |
| Username | `loki` |
| Data dir | `/home/loki/torrent-share/` |
| Torrent dir | `/home/loki/torrents/` |

Public download docs (magnet, SHA256, `.torrent` files): [`docs/DOWNLOAD.md`](../../../docs/DOWNLOAD.md).

Keep johnvm online while seeding. Internet peers need **TCP/UDP 51413** forwarded
to `10.9.0.185`.

## When this must run

1. After **every successful ISO build** that is the image under test.
2. After **every push to `main` or `master`** — seed the current ISO from johnvm.
3. When the user asks to publish or share the ISO.

## 1. SSH into the John VM

```bash
ssh loki@10.9.0.185
```

If you need to specify the key:

```bash
ssh -i ~/.ssh/id_ed25519 loki@10.9.0.185
```

## 2. Add a new file and make a torrent

Copy the file into the share directory:

```bash
cp /path/to/your-file.iso /home/loki/torrent-share/
chmod 644 /home/loki/torrent-share/your-file.iso
```

Create the `.torrent` file:

```bash
transmission-create \
  --outfile /home/loki/torrents/your-file.iso.torrent \
  --tracker udp://tracker.opentrackr.org:1337/announce \
  --tracker udp://open.tracker.cl:1337/announce \
  --tracker udp://tracker.openbittorrent.com:6969/announce \
  /home/loki/torrent-share/your-file.iso
```

Start seeding it:

```bash
transmission-remote -a /home/loki/torrents/your-file.iso.torrent -w /home/loki/torrent-share
transmission-remote -l
```

Wait until that torrent shows 100%.

Preferred automation:

```bash
./scripts/publish-iso-torrent-share.sh
```

`johnvm` disk is small. Keep **one** ISO on the share. Stop and remove the
previous MarvinOS torrent before adding a new image. Also re-create and re-seed
`SHA256SUMS`.

## 3. Share it

Give people either:

- the `.torrent` file from `/home/loki/torrents/` (and copy it into
  `docs/torrents/` in this repo), or
- the magnet link:

```bash
transmission-remote -t all -i | grep Magnet
```

To copy the ISO torrent file back to Blackbox:

```bash
scp loki@10.9.0.185:/home/loki/torrents/MarvinOS-0.1-trixie-amd64-20261219-151941.iso.torrent .
```

Then update `docs/DOWNLOAD.md` and `README.md` with the new filename, SHA256,
magnet, and info hash.

To stop sharing a file:

```bash
transmission-remote -l
transmission-remote -t 1 -r
```

## Current seed (update after each publish)

- ISO: `MarvinOS-0.1-trixie-amd64-20261219-151941.iso`
- SHA256: `ed131644fe86a076789412793f80c2dadf87fe30b5a2f066d02fef4f806e2469`
- Info hash: `2a3905a45695cac2dffb11938ca11c1d1e0ae118`
