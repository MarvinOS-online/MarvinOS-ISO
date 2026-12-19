#!/usr/bin/env bash
# Reassemble the MarvinOS ISO from the parts in this directory.
# Works on Linux and macOS. Verifies each part and the finished ISO with MD5.
#
# Usage:
#   ./assemble-marvinos-iso.sh [output.iso]
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="${HERE}/MD5SUMS"

if [[ ! -f "${MANIFEST}" ]]; then
  echo "error: missing ${MANIFEST}" >&2
  exit 1
fi

md5_of() {
  local file="$1"
  if command -v md5sum >/dev/null 2>&1; then
    md5sum "${file}" | awk '{print $1}'
  elif command -v md5 >/dev/null 2>&1; then
    md5 -q "${file}"
  elif command -v openssl >/dev/null 2>&1; then
    openssl md5 "${file}" | awk '{print $NF}'
  else
    echo "error: need md5sum, md5, or openssl to verify MD5 hashes" >&2
    exit 1
  fi
}

iso_name="$(awk '/^# source:/{print $3; exit}' "${MANIFEST}")"
if [[ -z "${iso_name}" ]]; then
  echo "error: MD5SUMS does not name the source ISO" >&2
  exit 1
fi

out="${1:-${HERE}/${iso_name}}"

declare -a part_names=()
declare -a part_hashes=()
iso_md5=""

while read -r hash name; do
  [[ -z "${hash}" || "${hash}" == \#* ]] && continue
  if [[ "${name}" == "${iso_name}" ]]; then
    iso_md5="${hash}"
    continue
  fi
  part_names+=("${name}")
  part_hashes+=("${hash}")
done <"${MANIFEST}"

if [[ "${#part_names[@]}" -eq 0 || -z "${iso_md5}" ]]; then
  echo "error: MD5SUMS is missing part hashes or the ISO hash" >&2
  exit 1
fi

echo "Checking ${#part_names[@]} parts..."
for i in "${!part_names[@]}"; do
  part="${HERE}/${part_names[$i]}"
  if [[ ! -f "${part}" ]]; then
    echo "error: missing part ${part_names[$i]}" >&2
    exit 1
  fi
  got="$(md5_of "${part}")"
  if [[ "${got}" != "${part_hashes[$i]}" ]]; then
    echo "error: MD5 mismatch for ${part_names[$i]}" >&2
    echo "  expected ${part_hashes[$i]}" >&2
    echo "  got      ${got}" >&2
    exit 1
  fi
  echo "  OK  ${part_names[$i]}"
done

echo "Assembling ${out}"
rm -f "${out}"
for name in "${part_names[@]}"; do
  cat "${HERE}/${name}" >>"${out}"
done

got="$(md5_of "${out}")"
if [[ "${got}" != "${iso_md5}" ]]; then
  echo "error: assembled ISO MD5 mismatch" >&2
  echo "  expected ${iso_md5}" >&2
  echo "  got      ${got}" >&2
  exit 1
fi

echo "Assembled ${out}"
echo "MD5 ${got}"
