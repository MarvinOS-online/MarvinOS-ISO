#!/usr/bin/env bash
# Split a MarvinOS ISO into parts smaller than 2 GiB and write MD5SUMS plus
# the assemble scripts into iso-parts/.
#
# Usage:
#   scripts/split-iso-parts.sh [path-to.iso]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PART_DIR="${MARVINOS_ISO_PART_DIR:-${ROOT}/iso-parts}"
# 1900 MiB stays under both 2 GB and GitHub's 2 GiB asset limit.
PART_MIB="${MARVINOS_ISO_PART_MIB:-1900}"
MAX_PART_BYTES=$((2 * 1024 * 1024 * 1024))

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

need() { command -v "$1" >/dev/null 2>&1 || { echo "error: need $1" >&2; exit 1; }; }
need split
need md5sum
need stat

iso_name="$(basename "${ISO}")"
iso_bytes="$(stat -c %s "${ISO}")"
iso_md5="$(md5sum "${ISO}" | awk '{print $1}')"

mkdir -p "${PART_DIR}"
# Drop the previous split. Keep the assemble scripts.
find "${PART_DIR}" -maxdepth 1 -type f \( -name '*.iso.part*' -o -name 'MD5SUMS' \) -delete

echo "==> Splitting ${iso_name} into ${PART_MIB} MiB parts under ${PART_DIR}"
prefix="${PART_DIR}/${iso_name}.part"
split -b "${PART_MIB}M" -d -a 3 "${ISO}" "${prefix}"

shopt -s nullglob
parts=( "${PART_DIR}/${iso_name}.part"* )
shopt -u nullglob
if [[ "${#parts[@]}" -eq 0 ]]; then
  echo "error: split produced no parts" >&2
  exit 1
fi

for part in "${parts[@]}"; do
  part_bytes="$(stat -c %s "${part}")"
  if [[ "${part_bytes}" -ge "${MAX_PART_BYTES}" ]]; then
    echo "error: $(basename "${part}") is ${part_bytes} bytes; parts must be under 2 GiB" >&2
    exit 1
  fi
done

{
  echo "# MarvinOS ISO parts"
  echo "# source: ${iso_name}"
  echo "# bytes: ${iso_bytes}"
  echo "# parts: ${#parts[@]}"
  echo "# part-mib: ${PART_MIB}"
  echo "# Verify and assemble:"
  echo "#   Linux/macOS: ./assemble-marvinos-iso.sh"
  echo "#   Windows:     powershell -ExecutionPolicy Bypass -File .\\assemble-marvinos-iso.ps1"
  echo
  for part in "${parts[@]}"; do
    md5sum "${part}" | sed "s|  ${PART_DIR}/|  |"
  done
  echo "${iso_md5}  ${iso_name}"
} >"${PART_DIR}/MD5SUMS"

for script in assemble-marvinos-iso.sh assemble-marvinos-iso.ps1 README.md; do
  if [[ ! -f "${ROOT}/iso-parts/${script}" ]]; then
    echo "error: missing ${ROOT}/iso-parts/${script}" >&2
    exit 1
  fi
  if [[ "${PART_DIR}" != "${ROOT}/iso-parts" ]]; then
    cp -f "${ROOT}/iso-parts/${script}" "${PART_DIR}/${script}"
  fi
done
chmod +x "${PART_DIR}/assemble-marvinos-iso.sh" "${ROOT}/iso-parts/assemble-marvinos-iso.sh"

echo "    parts=${#parts[@]}"
echo "    md5=${iso_md5}"
echo "    manifest=${PART_DIR}/MD5SUMS"
