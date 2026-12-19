# MarvinOS ISO parts

The installer image is larger than 2 GiB, so each build splits it into parts
smaller than 2 GiB. A local build writes those parts and `MD5SUMS` here.

GitHub rejects git files larger than 100 MiB, so the part files are not stored
in this repo. The public split download is the stable release:

https://github.com/MarvinOS-online/MarvinOS-ISO/releases/tag/stable

Those release assets are named `MarvinOS-latest.iso.part*`. Reassemble them
with the instructions in [docs/DOWNLOAD.md](../docs/DOWNLOAD.md).

The scripts in this directory reassemble a local build and check MD5 hashes.

## Linux or macOS

```bash
cd iso-parts
./assemble-marvinos-iso.sh
```

The script checks every part MD5, writes the ISO next to the parts, and checks
the finished ISO MD5.

## Windows

```powershell
cd iso-parts
powershell -ExecutionPolicy Bypass -File .\assemble-marvinos-iso.ps1
```

The PowerShell script does the same MD5 checks and writes the ISO next to the
parts.
