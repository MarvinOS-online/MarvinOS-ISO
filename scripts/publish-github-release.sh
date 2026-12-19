#!/usr/bin/env bash
# Publish the built MarvinOS ISO to a rolling GitHub Release.
#
# GitHub caps each release asset at 2 GiB. This ISO is ~19 GB, so we upload
# split parts (<1900 MiB each) plus checksums. Downloaders reassemble with cat.
#
# Channels (rolling tags — stable download URLs):
#   stable  ← branch main          → …/releases/download/stable/…
#   daily   ← branch daily-builds  → …/releases/download/daily/…
#
# Usage:
#   scripts/publish-github-release.sh [path-to.iso]
# Env:
#   MARVINOS_GH_RELEASE_CHANNEL=stable|daily   (else inferred from git branch)
#   MARVINOS_GH_RELEASE_REPO=MarvinOS-online/MarvinOS-ISO
#   MARVINOS_GH_RELEASE=0                      skip (also used by build.sh)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="${MARVINOS_GH_RELEASE_REPO:-MarvinOS-online/MarvinOS-ISO}"
PART_MIB="${MARVINOS_GH_RELEASE_PART_MIB:-1900}"

if [[ "${MARVINOS_GH_RELEASE:-1}" == "0" ]]; then
  echo "==> GitHub release publish skipped (MARVINOS_GH_RELEASE=0)"
  exit 0
fi

need() { command -v "$1" >/dev/null 2>&1 || { echo "error: need $1" >&2; exit 1; }; }
need gh
need sha256sum
need split
need git

ISO="${1:-}"
if [[ -z "${ISO}" ]]; then
  if [[ -L "${ROOT}/out/MarvinOS-latest.iso" || -f "${ROOT}/out/MarvinOS-latest.iso" ]]; then
    ISO="$(readlink -f "${ROOT}/out/MarvinOS-latest.iso")"
  fi
fi
if [[ -z "${ISO}" || ! -f "${ISO}" ]]; then
  echo "error: no ISO found (pass a path or build out/MarvinOS-latest.iso first)" >&2
  exit 1
fi

branch="$(git -C "${ROOT}" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
channel="${MARVINOS_GH_RELEASE_CHANNEL:-}"
if [[ -z "${channel}" ]]; then
  case "${branch}" in
    main) channel=stable ;;
    daily-builds) channel=daily ;;
    *)
      echo "error: branch '${branch}' is not main or daily-builds;" >&2
      echo "       set MARVINOS_GH_RELEASE_CHANNEL=stable|daily" >&2
      exit 1
      ;;
  esac
fi
case "${channel}" in
  stable|daily) ;;
  *) echo "error: channel must be stable or daily (got ${channel})" >&2; exit 1 ;;
esac

tag="${channel}"
iso_name="$(basename "${ISO}")"
iso_bytes="$(stat -c %s "${ISO}")"
iso_sha="$(sha256sum "${ISO}" | awk '{print $1}')"
stamp="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
commit="$(git -C "${ROOT}" rev-parse --short HEAD 2>/dev/null || echo unknown)"

workdir="$(mktemp -d "${TMPDIR:-/tmp}/marvinos-gh-release.XXXXXX")"
cleanup() { rm -rf "${workdir}"; }
trap cleanup EXIT

echo "==> Publishing GitHub release channel=${channel} tag=${tag}"
echo "    iso=${ISO} ($(numfmt --to=iec-i --suffix=B "${iso_bytes}" 2>/dev/null || echo "${iso_bytes} bytes"))"
echo "    sha256=${iso_sha}"
echo "    splitting into ${PART_MIB} MiB parts (GitHub 2 GiB asset limit)…"

prefix="${workdir}/MarvinOS-latest.iso.part"
split -b "${PART_MIB}M" -d -a 2 "${ISO}" "${prefix}"
shopt -s nullglob
parts=( "${workdir}"/MarvinOS-latest.iso.part* )
shopt -u nullglob
if [[ "${#parts[@]}" -eq 0 ]]; then
  echo "error: split produced no parts" >&2
  exit 1
fi
echo "    parts=${#parts[@]}"

{
  echo "# MarvinOS ISO — channel ${channel} (${tag})"
  echo "# Built: ${stamp}  commit: ${commit}  source file: ${iso_name}"
  echo "# Reassemble: cat MarvinOS-latest.iso.part* > MarvinOS-latest.iso"
  echo "# Verify:    sha256sum -c SHA256SUMS"
  echo
  echo "${iso_sha}  MarvinOS-latest.iso"
  for p in "${parts[@]}"; do
    sha256sum "${p}" | sed "s|${workdir}/||"
  done
} >"${workdir}/SHA256SUMS"

cat >"${workdir}/README-DOWNLOAD.txt" <<EOF
MarvinOS ISO download (${channel})
==================================

GitHub limits each release file to under 2 GiB. This image is larger, so it is
published as numbered parts.

1. Download every MarvinOS-latest.iso.part* file and SHA256SUMS from:
   https://github.com/${REPO}/releases/download/${tag}/

2. Reassemble (Linux/macOS):
   cat MarvinOS-latest.iso.part* > MarvinOS-latest.iso

3. Verify:
   sha256sum -c SHA256SUMS
   # expect: MarvinOS-latest.iso: OK

Source ISO name: ${iso_name}
SHA256:          ${iso_sha}
Git commit:      ${commit}
Published (UTC): ${stamp}
Channel / tag:   ${channel} / ${tag}
EOF

notes="$(mktemp)"
cat >"${notes}" <<EOF
## MarvinOS ISO — \`${channel}\` channel

| | |
|---|---|
| **Stable download tag** | [\`${tag}\`](https://github.com/${REPO}/releases/tag/${tag}) |
| **Source ISO** | \`${iso_name}\` |
| **SHA256** | \`${iso_sha}\` |
| **Git commit** | \`${commit}\` |
| **Published (UTC)** | ${stamp} |

### Download

GitHub release assets are capped at **2 GiB** each. Download **all**
\`MarvinOS-latest.iso.part*\` files plus \`SHA256SUMS\`, then:

\`\`\`bash
cat MarvinOS-latest.iso.part* > MarvinOS-latest.iso
sha256sum -c SHA256SUMS
\`\`\`

Direct asset base URL (append filenames):

\`https://github.com/${REPO}/releases/download/${tag}/\`

See \`README-DOWNLOAD.txt\` on this release for the same instructions.
EOF

# Floating tag at current HEAD so the release tracks this tree.
git -C "${ROOT}" tag -f "${tag}" HEAD
if git -C "${ROOT}" remote get-url origin >/dev/null 2>&1; then
  git -C "${ROOT}" push -f origin "refs/tags/${tag}"
fi

if gh release view "${tag}" --repo "${REPO}" >/dev/null 2>&1; then
  echo "==> Deleting previous ${tag} release (rolling channel)"
  gh release delete "${tag}" --repo "${REPO}" --yes
fi

echo "==> Creating release ${tag}"
gh release create "${tag}" \
  --repo "${REPO}" \
  --title "MarvinOS ISO (${channel}) — ${iso_name}" \
  --notes-file "${notes}" \
  --target "$(git -C "${ROOT}" rev-parse HEAD)"

echo "==> Uploading assets"
gh release upload "${tag}" --repo "${REPO}" \
  "${workdir}/SHA256SUMS" \
  "${workdir}/README-DOWNLOAD.txt" \
  "${parts[@]}"

rm -f "${notes}"
echo "==> Done. Channel URL:"
echo "    https://github.com/${REPO}/releases/tag/${tag}"
echo "    Asset base: https://github.com/${REPO}/releases/download/${tag}/"
