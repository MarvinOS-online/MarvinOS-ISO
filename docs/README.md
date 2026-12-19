# Vendor documentation (offline)

Public ISO download, torrent, and stable release parts:
[DOWNLOAD.md](DOWNLOAD.md). Install and fleet guides: [user/](user/).

**Hard rule for agents:** Before changing Calamares config, shellprocess hooks,
initramfs/LUKS install behavior, or QMP-based VM automation, **read the relevant
files in this tree first** (and skim related modules). Do not rely on memory of
past chats.

Upstream sources (re-fetch when upgrading Calamares / QEMU):

| Area | Upstream |
|------|----------|
| Calamares deploy / config | https://calamares.codeberg.page/docs/ |
| Calamares module sample `.conf` (embedded docs) | https://github.com/calamares/calamares |
| QEMU QMP | https://www.qemu.org/docs/master/interop/ |

## Layout

```
docs/
  README.md                 ← this file
  calamares/
    documentation.txt
    deploy-guide.txt
    deploy-configuration.txt
    docs-deploy-luks.txt    ← LUKS deployer notes
    docs-test-guide.txt     ← tester’s guide
    modules/*.conf          ← sample configs with inline documentation
  qemu-qmp/
    qmp-spec.html           ← full QMP reference (large)
    qemu-monitor.html
    qmp-spec-readme.rst
```

## MarvinOS-critical excerpts (from upstream samples)

### `initramfs` module (`modules/initramfs.conf`)

On Debian/live-build ISOs, **purge `live-*` packages on the target before
`update-initramfs`**. `live-config` dpkg-diverts `update-initramfs` and can make
the stock Calamares initramfs job a no-op (empty cryptroot in the target
initrd → BusyBox instead of LUKS). MarvinOS’s `marvinos-update-initramfs`
wrapper exists because of this documented footgun.

### `shellprocess` module (`modules/shellprocess.conf`)

- `dontChroot: false` → commands run in the **target**; `${ROOT}` is `/`.
- `dontChroot: true` → commands run on the **live host**; `${ROOT}` is the
  target mount point (use `${ROOT}` in paths).
- Default **timeout is 30s** (sample shows 10) — tune for long jobs.
- Leading `-` ignores command failure (make-style).

### LUKS (`docs-deploy-luks.txt`)

Read before changing partition/encryption/initramfs ordering. Plain `/boot` +
LUKS root has specific crypttab/initramfs expectations.

## Refresh

```bash
# Re-run the fetch commands from the agent session that populated this tree,
# or curl the URLs in the table above into the matching paths.
```
