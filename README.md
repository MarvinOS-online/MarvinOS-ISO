# MarvinOS ISO

Debian Trixie **live-build + Calamares** installer for MarvinOS. Preinstalls the
[`marvinos-desktop`](https://github.com/MarvinOS-online/MarvinOS-AIFS) package
and stages an offline asset plant for first-boot setup.

**Product map / pins:** [MarvinOS-online/MarvinOS](https://github.com/MarvinOS-online/MarvinOS)  
**Stack + apt updates:** [MarvinOS-online/MarvinOS-AIFS](https://github.com/MarvinOS-online/MarvinOS-AIFS)  
  → `https://marvinos-online.github.io/MarvinOS-AIFS/`

Agent notes: [AGENTS.md](AGENTS.md).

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
