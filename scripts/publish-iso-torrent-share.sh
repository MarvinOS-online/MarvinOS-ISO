#!/usr/bin/env bash
# Publish the current MarvinOS ISO to the johnvm BitTorrent share and seed it.
#
# Usage:
#   scripts/publish-iso-torrent-share.sh [path-to.iso]
# Env:
#   MARVINOS_TORRENT_SSH=loki@10.9.0.185
#   MARVINOS_TORRENT_SSH_KEY=~/.ssh/id_ed25519
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SSH_TARGET="${MARVINOS_TORRENT_SSH:-loki@10.9.0.185}"
SSH_KEY="${MARVINOS_TORRENT_SSH_KEY:-${HOME}/.ssh/id_ed25519}"
SHARE="/home/loki/torrent-share"
TORRENTS="/home/loki/torrents"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=20 -i "${SSH_KEY}")
SCP=(scp -o BatchMode=yes -o ConnectTimeout=20 -i "${SSH_KEY}")

ISO="${1:-}"
if [[ -z "${ISO}" ]]; then
  if [[ -e "${ROOT}/out/MarvinOS-latest.iso" ]]; then
    ISO="$(readlink -f "${ROOT}/out/MarvinOS-latest.iso")"
  fi
fi
if [[ -z "${ISO}" || ! -f "${ISO}" ]]; then
  echo "error: no ISO (pass a path or build out/MarvinOS-latest.iso first)" >&2
  exit 1
fi

iso_name="$(basename "${ISO}")"
echo "==> Hashing ${iso_name}"
iso_sha="$(sha256sum "${ISO}" | awk '{print $1}')"
iso_bytes="$(stat -c %s "${ISO}")"

echo "==> Checking ${SSH_TARGET}"
"${SSH[@]}" "${SSH_TARGET}" "hostname; whoami; mkdir -p '${SHARE}' '${TORRENTS}'"
remote_avail="$("${SSH[@]}" "${SSH_TARGET}" "df -PB1 '${SHARE}' | awk 'NR==2{print \$4}'")"
if [[ "${remote_avail}" -lt $((iso_bytes + 512*1024*1024)) ]]; then
  echo "error: ${SSH_TARGET} has only ${remote_avail} bytes free; need ~${iso_bytes}" >&2
  echo "       remove the previous ISO from ${SHARE} first if this is a replacement" >&2
  exit 1
fi

echo "==> Stopping previous MarvinOS / SHA256SUMS torrents"
"${SSH[@]}" "${SSH_TARGET}" 'transmission-remote -l' || true
# Remove by name without deleting local data until we replace files.
"${SSH[@]}" "${SSH_TARGET}" 'bash -s' <<'REMOTE'
set -euo pipefail
ids=$(transmission-remote -l | awk 'NR>1 && $NF != "Name" && $0 !~ /^Sum:/ {print $1}')
for id in ${ids}; do
  name=$(transmission-remote -t "${id}" -i | awk -F': ' '/^  Name:/{print $2; exit}')
  case "${name}" in
    MarvinOS*.iso|SHA256SUMS|MarvinOS-latest.iso)
      echo "    remove torrent ${id} (${name})"
      transmission-remote -t "${id}" -r
      ;;
  esac
done
REMOTE

echo "==> Replacing share files"
"${SSH[@]}" "${SSH_TARGET}" "find '${SHARE}' -maxdepth 1 -type f \\( -name 'MarvinOS*.iso' -o -name 'SHA256SUMS' \\) -delete; find '${TORRENTS}' -maxdepth 1 -type f \\( -name 'MarvinOS*.iso.torrent' -o -name 'SHA256SUMS.torrent' \\) -delete"
"${SCP[@]}" "${ISO}" "${SSH_TARGET}:${SHARE}/${iso_name}"
"${SSH[@]}" "${SSH_TARGET}" "chmod 644 '${SHARE}/${iso_name}'; ln -f '${SHARE}/${iso_name}' '${SHARE}/MarvinOS-latest.iso'"

sums="$(mktemp)"
{
  echo "${iso_sha}  ${iso_name}"
  echo "${iso_sha}  MarvinOS-latest.iso"
} >"${sums}"
"${SCP[@]}" "${sums}" "${SSH_TARGET}:${SHARE}/SHA256SUMS"
"${SSH[@]}" "${SSH_TARGET}" "chmod 644 '${SHARE}/SHA256SUMS'"
rm -f "${sums}"

echo "==> Creating torrents and seeding"
"${SSH[@]}" "${SSH_TARGET}" "bash -s" <<REMOTE
set -euo pipefail
transmission-create \\
  --outfile '${TORRENTS}/${iso_name}.torrent' \\
  --tracker udp://tracker.opentrackr.org:1337/announce \\
  --tracker udp://open.tracker.cl:1337/announce \\
  --tracker udp://tracker.openbittorrent.com:6969/announce \\
  '${SHARE}/${iso_name}'
transmission-create \\
  --outfile '${TORRENTS}/SHA256SUMS.torrent' \\
  --tracker udp://tracker.opentrackr.org:1337/announce \\
  --tracker udp://open.tracker.cl:1337/announce \\
  --tracker udp://tracker.openbittorrent.com:6969/announce \\
  '${SHARE}/SHA256SUMS'
transmission-remote -a '${TORRENTS}/${iso_name}.torrent' -w '${SHARE}'
transmission-remote -a '${TORRENTS}/SHA256SUMS.torrent' -w '${SHARE}'
for i in \$(seq 1 60); do
  transmission-remote -l
  if transmission-remote -l | grep -F '${iso_name}' | grep -q '100%'; then
    break
  fi
  sleep 2
done
transmission-remote -t all -i | grep -E 'Name:|Hash:|Magnet:'
REMOTE

mkdir -p "${ROOT}/docs/torrents"
"${SCP[@]}" "${SSH_TARGET}:${TORRENTS}/${iso_name}.torrent" "${ROOT}/docs/torrents/"
"${SCP[@]}" "${SSH_TARGET}:${TORRENTS}/SHA256SUMS.torrent" "${ROOT}/docs/torrents/"

echo "==> Published"
echo "    sha256=${iso_sha}"
echo "    torrent=${ROOT}/docs/torrents/${iso_name}.torrent"
echo "    update README.md and docs/DOWNLOAD.md with the new magnet / hash"
