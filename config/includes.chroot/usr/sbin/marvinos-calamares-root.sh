# Shared Calamares target-root discovery for dontChroot shellprocess scripts.
# Prefer the mounted calamares chroot (proc trick) — tempfile names vary.
marvinos_resolve_calamares_root() {
  local cand
  for cand in "${1:-}" "${ROOT:-}" "${MARVINOS_TARGET_ROOT:-}"; do
    cand="${cand//\'/}"
    cand="${cand//\"/}"
    if [[ -n "${cand}" && -d "${cand}/etc" && -d "${cand}/usr" ]]; then
      echo "${cand}"
      return 0
    fi
  done
  cand="$(mount 2>/dev/null | grep proc | grep calamares | awk '{print $3}' | sed -e 's#/proc##g' | head -1 || true)"
  if [[ -n "${cand}" && -d "${cand}/etc" && -d "${cand}/usr" ]]; then
    echo "${cand}"
    return 0
  fi
  while read -r cand; do
    if [[ -d "${cand}/etc" && -d "${cand}/usr" ]]; then
      echo "${cand}"
      return 0
    fi
  done < <(find /tmp /var/tmp /run -maxdepth 2 -type d -name 'calamares-root-*' 2>/dev/null || true)
  for cand in /tmp/calamares-root-* /var/tmp/calamares-root-* /run/calamares-root-* /tmp/calamares-*/root; do
    if [[ -d "${cand}/etc" && -d "${cand}/usr" ]]; then
      echo "${cand}"
      return 0
    fi
  done
  while read -r cand; do
    [[ -f "${cand}/etc/os-release" ]] || continue
    echo "${cand}"
    return 0
  done < <(findmnt -nlo TARGET -t btrfs,ext4 2>/dev/null | grep -E '^/(tmp|var/tmp)/' || true)
  return 1
}
