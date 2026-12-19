#!/usr/bin/env bash
# Stage offline assets for the live ISO → vendor/offline/ and
# config/includes.binary/marvinos-offline/ (ISO root, not squashfs).
#
# Layout must match AIFS native/bin/offline-bundle-paths.sh:
#   ollama/  qdrant/  pip-wheels/  vision/  whisper/  nvidia/  piper/  licenses/
#
# Env overrides:
#   MARVINOS_OLLAMA_MODELS_SRC   default /var/lib/marvinos/ollama/models
#   MARVINOS_PIPER_SRC           default /opt/MarvinOS_Data/openedai-speech
#   MARVINOS_NVIDIA_RUN          default /var/cache/marvinos/nvidia/NVIDIA-Linux-x86_64-580.196.11.run
#   MARVINOS_VISION_SRC          default /opt/MarvinOS_Data/models/vision
#   MARVINOS_WHISPER_SRC         default /opt/MarvinOS_Data/whisper/models--Systran--faster-whisper-small
#   MARVINOS_AIFS_ROOT           default ../fitlab-core-main
#   MARVINOS_OFFLINE_SKIP_NVIDIA_OPEN=1  skip apt-download of nvidia-open debs
#   MARVINOS_OFFLINE_SKIP_PIP=1          skip pip wheel download
#   MARVINOS_QDRANT_VER          default v1.13.4
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${ROOT}/vendor/offline"
BINARY_OUT="${ROOT}/config/includes.binary/marvinos-offline"
: "${MARVINOS_OLLAMA_MODELS_SRC:=/var/lib/marvinos/ollama/models}"
: "${MARVINOS_PIPER_SRC:=/opt/MarvinOS_Data/openedai-speech}"
: "${MARVINOS_NVIDIA_RUN:=/var/cache/marvinos/nvidia/NVIDIA-Linux-x86_64-580.196.11.run}"
: "${MARVINOS_NVIDIA_VER:=580.196.11}"
: "${MARVINOS_VISION_SRC:=/opt/MarvinOS_Data/models/vision}"
: "${MARVINOS_WHISPER_SRC:=/opt/MarvinOS_Data/whisper/models--Systran--faster-whisper-small}"
: "${MARVINOS_AIFS_ROOT:=${ROOT}/../fitlab-core-main}"
: "${MARVINOS_QDRANT_VER:=v1.13.4}"
: "${MARVINOS_OLLAMA_BIN:=/usr/local/bin/ollama}"
: "${MARVINOS_OLLAMA_LIB:=/usr/local/lib/ollama}"

MODELS=(
  "qwen2.5:1.5b"
  "qwen2.5:7b"
  "qwen3-embedding:0.6b"
  "qwen3-vl:4b"
)
PIPER_VOICES=(
  "en_US-libritts-high"
  "en_US-kristin-medium"
  "en_US-joe-medium"
  "en_US-sam-medium"
  "en_GB-northern_english_male-medium"
)

# Reuse a complete tree (avoids wiping 10G+ on every prepare). Force with MARVINOS_OFFLINE_FORCE=1.
bundle_complete() {
  local root="$1"
  [[ -d "${root}/pip-wheels" ]] || return 1
  [[ "$(find "${root}/pip-wheels" -maxdepth 1 -name '*.whl' 2>/dev/null | wc -l)" -ge 10 ]] || return 1
  # odfpy ships as sdist — offline installs need setuptools in the wheelhouse
  [[ -n "$(find "${root}/pip-wheels" -maxdepth 1 -name 'setuptools-*.whl' 2>/dev/null | head -n1)" ]] || return 1
  # Full Ollama runtime required (bin alone → embeddings/generate 500).
  if [[ -f "${root}/ollama/ollama-linux-amd64.tar.zst" \
     || -f "${root}/ollama/ollama-linux-amd64.tgz" \
     || -f "${root}/ollama/ollama-linux-amd64.tar.gz" ]]; then
    :
  elif [[ -x "${root}/ollama/bin/ollama" && -x "${root}/ollama/lib/ollama/llama-server" ]]; then
    :
  else
    return 1
  fi
  [[ -d "${root}/ollama/models/blobs" ]] || return 1
  [[ -x "${root}/qdrant/qdrant" || -f "${root}/qdrant/qdrant-x86_64-unknown-linux-musl.tar.gz" ]] || return 1
  [[ "$(find "${root}/vision" -maxdepth 1 -name '*.onnx' 2>/dev/null | wc -l)" -ge 1 ]] || return 1
  [[ -d "${root}/whisper/models--Systran--faster-whisper-small" ]] || return 1
  nvidia_open_debs_complete "${root}/nvidia/debs" || return 1
  [[ -f "${root}/licenses/NVIDIA-Driver-LICENSE.txt" ]] || return 1
  return 0
}

# Offline nvidia-open needs the NVIDIA package closure, not a handful of meta
# packages. Missing firmware-nvidia-gsp / libcuda1 left omen with unpacked
# debs and no kernel module. Pascal build hosts pin the CUDA driver repo at
# -1, so resolve/download with apt preferences disabled.
nvidia_open_debs_complete() {
  local dir="$1"
  [[ -d "${dir}" ]] || return 1
  compgen -G "${dir}/nvidia-open_*.deb" >/dev/null 2>&1 || return 1
  compgen -G "${dir}/nvidia-kernel-open-dkms_*.deb" >/dev/null 2>&1 || return 1
  if ! compgen -G "${dir}/firmware-nvidia-gsp_*.deb" >/dev/null 2>&1 \
    && ! compgen -G "${dir}/nvidia-firmware_*.deb" >/dev/null 2>&1; then
    return 1
  fi
  if ! compgen -G "${dir}/nvidia-installer-cleanup_*.deb" >/dev/null 2>&1 \
    && ! compgen -G "${dir}/nvidia-kernel-support_*.deb" >/dev/null 2>&1; then
    return 1
  fi
  if ! compgen -G "${dir}/libcuda1_*.deb" >/dev/null 2>&1 \
    && ! compgen -G "${dir}/libnvidia-compute-*.deb" >/dev/null 2>&1; then
    return 1
  fi
  # Debian 550 libopencl conflicts with CUDA nvidia-opencl-icd.
  if compgen -G "${dir}/nvidia-libopencl1_*.deb" >/dev/null 2>&1 \
    && compgen -G "${dir}/nvidia-opencl-icd_*.deb" >/dev/null 2>&1; then
    return 1
  fi
  compgen -G "${dir}/libxnvctrl0_*.deb" >/dev/null 2>&1 || return 1
  # Reject a mixed/old closure such as 590 libs next to a 620 meta package.
  local open_ver dkms_ver
  open_ver="$(basename "$(compgen -G "${dir}/nvidia-open_*.deb" | head -n1)")"
  dkms_ver="$(basename "$(compgen -G "${dir}/nvidia-kernel-open-dkms_*.deb" | head -n1)")"
  open_ver="${open_ver#nvidia-open_}"
  open_ver="${open_ver%%_*}"
  dkms_ver="${dkms_ver#nvidia-kernel-open-dkms_}"
  dkms_ver="${dkms_ver%%_*}"
  [[ "${open_ver}" == "${dkms_ver}" ]] || return 1
  return 0
}

bundle_complete_except_nvidia() {
  local root="$1"
  [[ -d "${root}/pip-wheels" ]] || return 1
  [[ "$(find "${root}/pip-wheels" -maxdepth 1 -name '*.whl' 2>/dev/null | wc -l)" -ge 10 ]] || return 1
  [[ -n "$(find "${root}/pip-wheels" -maxdepth 1 -name 'setuptools-*.whl' 2>/dev/null | head -n1)" ]] || return 1
  if [[ -f "${root}/ollama/ollama-linux-amd64.tar.zst" \
     || -f "${root}/ollama/ollama-linux-amd64.tgz" \
     || -f "${root}/ollama/ollama-linux-amd64.tar.gz" ]]; then
    :
  elif [[ -x "${root}/ollama/bin/ollama" && -x "${root}/ollama/lib/ollama/llama-server" ]]; then
    :
  else
    return 1
  fi
  [[ -d "${root}/ollama/models/blobs" ]] || return 1
  [[ -x "${root}/qdrant/qdrant" || -f "${root}/qdrant/qdrant-x86_64-unknown-linux-musl.tar.gz" ]] || return 1
  [[ "$(find "${root}/vision" -maxdepth 1 -name '*.onnx' 2>/dev/null | wc -l)" -ge 1 ]] || return 1
  [[ -d "${root}/whisper/models--Systran--faster-whisper-small" ]] || return 1
  [[ -f "${root}/licenses/NVIDIA-Driver-LICENSE.txt" ]] || return 1
  return 0
}

stage_nvidia_open_debs() {
  local dest="$1"
  local empty_prefs pages pages_off pkg
  mkdir -p "${dest}"
  empty_prefs="$(mktemp -d /tmp/marvinos-apt-prefs-XXXXXX)"
  pages="/etc/apt/sources.list.d/marvinos-aifs.list"
  pages_off=""
  (
    set -euo pipefail
    cd "${dest}"
    if [[ ! -f cuda-keyring_1.1-1_all.deb ]]; then
      curl -fsSL -o cuda-keyring_1.1-1_all.deb \
        "https://developer.download.nvidia.com/compute/cuda/repos/debian13/x86_64/cuda-keyring_1.1-1_all.deb" \
        || curl -fsSL -o cuda-keyring_1.1-1_all.deb \
        "https://developer.download.nvidia.com/compute/cuda/repos/debian12/x86_64/cuda-keyring_1.1-1_all.deb"
    fi
    sudo dpkg -i "./cuda-keyring_1.1-1_all.deb"
    if [[ -f "${pages}" ]]; then
      pages_off="${pages}.marvinos-stage-off"
      sudo mv -f "${pages}" "${pages_off}"
    fi
    upd=0
    sudo apt-get update -qq || upd=$?
    if [[ -n "${pages_off}" && -f "${pages_off}" ]]; then
      sudo mv -f "${pages_off}" "${pages}"
    fi
    [[ "${upd}" -eq 0 ]] || exit "${upd}"
    mapfile -t NV_PKGS < <(
      apt-cache -o Dir::Etc::Preferences=/dev/null \
        -o Dir::Etc::PreferencesParts="${empty_prefs}" \
        depends --recurse --no-recommends --no-suggests \
        --no-conflicts --no-breaks --no-replaces --no-enhances nvidia-open \
        | awk '/^[A-Za-z0-9][A-Za-z0-9+._-]*$/ { print $1 }' \
        | sort -u
    )
    if ((${#NV_PKGS[@]} == 0)); then
      echo "    ERROR: could not resolve nvidia-open dependency closure" >&2
      exit 1
    fi
    cuda_idx="$(mktemp /tmp/marvinos-cuda-pkgs-XXXXXX)"
    curl -fsSL -o "${cuda_idx}" \
      "https://developer.download.nvidia.com/compute/cuda/repos/debian13/x86_64/Packages" \
      || curl -fsSL -o "${cuda_idx}" \
      "https://developer.download.nvidia.com/compute/cuda/repos/debian12/x86_64/Packages"
    declare -A CUDA_VER=()
    pkg_name=""
    pkg_ver=""
    while IFS= read -r line || [[ -n "${line}" ]]; do
      case "${line}" in
        Package:\ *) pkg_name="${line#Package: }" ;;
        Version:\ *)
          pkg_ver="${line#Version: }"
          if [[ -n "${pkg_name}" ]]; then
            if [[ -z "${CUDA_VER[${pkg_name}]:-}" ]] \
              || dpkg --compare-versions "${pkg_ver}" gt "${CUDA_VER[${pkg_name}]}"; then
              CUDA_VER["${pkg_name}"]="${pkg_ver}"
            fi
          fi
          ;;
        "") pkg_name=""; pkg_ver="" ;;
      esac
    done <"${cuda_idx}"
    rm -f "${cuda_idx}"
    for pkg in "${NV_PKGS[@]}"; do
      if [[ -n "${CUDA_VER[${pkg}]:-}" ]]; then
        # Keep Debian's already-installed dkms; CUDA's newer dkms is optional.
        [[ "${pkg}" == "dkms" ]] && continue
        apt-get -o Dir::Etc::Preferences=/dev/null \
          -o Dir::Etc::PreferencesParts="${empty_prefs}" \
          download "${pkg}=${CUDA_VER[${pkg}]}"
      elif [[ "${pkg}" == "nvidia-installer-cleanup" ]]; then
        apt-get -o Dir::Etc::Preferences=/dev/null \
          -o Dir::Etc::PreferencesParts="${empty_prefs}" \
          download "${pkg}"
      fi
    done
  )
  rm -rf "${empty_prefs}"
  if ! nvidia_open_debs_complete "${dest}"; then
    echo "    ERROR: nvidia/debs is missing the nvidia-open closure" >&2
    echo "    need nvidia-open, nvidia-kernel-open-dkms, firmware-nvidia-gsp/nvidia-firmware," >&2
    echo "    nvidia-installer-cleanup or nvidia-kernel-support, and libcuda1/libnvidia-compute" >&2
    ls -1 "${dest}" >&2 || true
    return 1
  fi
  echo "    nvidia/debs: $(ls "${dest}" 2>/dev/null | wc -l) files ($(du -sh "${dest}" 2>/dev/null | cut -f1))"
}

if [[ "${MARVINOS_OFFLINE_FORCE:-0}" != "1" ]] && bundle_complete "${OUT}" && bundle_complete "${BINARY_OUT}"; then
  echo "==> Offline bundle already complete at ${BINARY_OUT} — skipping restage"
  echo "    (set MARVINOS_OFFLINE_FORCE=1 to rebuild)"
  # Refresh Calamares EULA / chroot license copies from existing tree
  EULA_BASE="${ROOT}/config/includes.chroot/usr/share/calamares"
  mkdir -p \
    "${EULA_BASE}/nvidia-eula" \
    "${EULA_BASE}/nvidia-cuda-eula" \
    "${EULA_BASE}/marvinos-agpl" \
    "${EULA_BASE}/marvinos-asis"
  [[ -f "${OUT}/licenses/NVIDIA-Driver-LICENSE.txt" ]] \
    && cp -f "${OUT}/licenses/NVIDIA-Driver-LICENSE.txt" "${EULA_BASE}/nvidia-eula/LICENSE"
  [[ -f "${OUT}/licenses/NVIDIA-CUDA-Redistributable-EULA.txt" ]] \
    && cp -f "${OUT}/licenses/NVIDIA-CUDA-Redistributable-EULA.txt" "${EULA_BASE}/nvidia-cuda-eula/LICENSE"
  [[ -f "${OUT}/licenses/AGPLv3.txt" ]] && cp -f "${OUT}/licenses/AGPLv3.txt" "${EULA_BASE}/marvinos-agpl/LICENSE"
  [[ -f "${OUT}/licenses/AS-IS.txt" ]] && cp -f "${OUT}/licenses/AS-IS.txt" "${EULA_BASE}/marvinos-asis/LICENSE"
  mkdir -p "${ROOT}/config/includes.chroot/usr/share/marvinos/licenses"
  cp -a "${OUT}/licenses/." "${ROOT}/config/includes.chroot/usr/share/marvinos/licenses/" 2>/dev/null || true
  echo "==> Offline bundle ready: $(du -sh "${BINARY_OUT}" | cut -f1)"
  exit 0
fi

# Keep the 10G+ model/runtime plant when only the NVIDIA deb closure is stale.
if [[ "${MARVINOS_OFFLINE_FORCE:-0}" != "1" ]] \
  && bundle_complete_except_nvidia "${OUT}" \
  && bundle_complete_except_nvidia "${BINARY_OUT}"; then
  echo "==> Refreshing incomplete nvidia/debs without restaging the full offline bundle"
  if [[ "${MARVINOS_OFFLINE_SKIP_NVIDIA_OPEN:-0}" != "1" ]]; then
    rm -rf "${OUT}/nvidia/debs"
    mkdir -p "${OUT}/nvidia/debs"
    stage_nvidia_open_debs "${OUT}/nvidia/debs"
  fi
  mkdir -p "${BINARY_OUT}/nvidia/debs"
  rm -rf "${BINARY_OUT}/nvidia/debs"
  cp -a "${OUT}/nvidia/debs" "${BINARY_OUT}/nvidia/debs"
  echo "==> Offline bundle ready: $(du -sh "${BINARY_OUT}" | cut -f1)"
  exit 0
fi

echo "==> Staging MarvinOS offline bundle → ${OUT}"
rm -rf "${OUT}"
mkdir -p \
  "${OUT}/nvidia/debs" \
  "${OUT}/ollama/bin" \
  "${OUT}/ollama/lib/ollama" \
  "${OUT}/ollama/models" \
  "${OUT}/qdrant" \
  "${OUT}/pip-wheels" \
  "${OUT}/vision" \
  "${OUT}/whisper" \
  "${OUT}/piper" \
  "${OUT}/licenses"

# --- NVIDIA proprietary .run (legacy Maxwell/Pascal/Volta path) ---
if [[ ! -f "${MARVINOS_NVIDIA_RUN}" ]]; then
  echo "    downloading NVIDIA ${MARVINOS_NVIDIA_VER} .run (not cached)"
  mkdir -p "$(dirname "${MARVINOS_NVIDIA_RUN}")"
  curl -fSL --retry 3 -o "${MARVINOS_NVIDIA_RUN}.part" \
    "https://download.nvidia.com/XFree86/Linux-x86_64/${MARVINOS_NVIDIA_VER}/NVIDIA-Linux-x86_64-${MARVINOS_NVIDIA_VER}.run"
  mv "${MARVINOS_NVIDIA_RUN}.part" "${MARVINOS_NVIDIA_RUN}"
fi
cp -f "${MARVINOS_NVIDIA_RUN}" "${OUT}/nvidia/NVIDIA-Linux-x86_64-${MARVINOS_NVIDIA_VER}.run"
echo "    nvidia .run $(du -h "${OUT}/nvidia/NVIDIA-Linux-x86_64-${MARVINOS_NVIDIA_VER}.run" | cut -f1)"

# Driver EULA from .run
tmpnv="$(mktemp -u -d /tmp/marvinos-nv-XXXXXX)"
if sh "${MARVINOS_NVIDIA_RUN}" --extract-only --target "${tmpnv}" >/dev/null 2>&1; then
  lic=""
  if [[ -f "${tmpnv}/LICENSE" ]]; then
    lic="${tmpnv}/LICENSE"
  else
    lic="$(find "${tmpnv}" -maxdepth 2 -type f -name LICENSE ! -path '*/supported-gpus/*' | head -1 || true)"
  fi
  if [[ -n "${lic}" ]]; then
    cp -f "${lic}" "${OUT}/licenses/NVIDIA-Driver-LICENSE.txt"
    cp -f "${lic}" "${OUT}/licenses/NVIDIA-CUDA-Driver-LICENSE.txt"
    cp -f "${lic}" "${OUT}/nvidia/LICENSE"
  fi
fi
rm -rf "${tmpnv}"
if [[ ! -f "${OUT}/licenses/NVIDIA-Driver-LICENSE.txt" ]]; then
  echo "error: could not extract NVIDIA LICENSE from .run" >&2
  exit 1
fi
echo "    nvidia driver EULA staged"

# CUDA / cuDNN redistributable EULA (separate from driver)
if curl -fsSL --retry 2 -o "${OUT}/licenses/NVIDIA-CUDA-Redistributable-EULA.txt" \
  "https://docs.nvidia.com/cuda/eula/index.html" 2>/dev/null \
  && [[ -s "${OUT}/licenses/NVIDIA-CUDA-Redistributable-EULA.txt" ]]; then
  echo "    CUDA redistributable EULA (HTML docs) staged"
else
  cat >"${OUT}/licenses/NVIDIA-CUDA-Redistributable-EULA.txt" <<'EOF'
NVIDIA CUDA Toolkit / cuDNN Redistributable Components
======================================================

MarvinOS ships selected CUDA 12 runtime libraries (including cuBLAS and cuDNN
via the nvidia-cublas-cu12 and nvidia-cudnn-cu12 wheels) solely for use with
MarvinOS applications (e.g. Whisper / ctranslate2), under NVIDIA's Software
Development Kit End User License Agreement and CUDA Toolkit Supplement.

By accepting this checkbox you agree to NVIDIA's terms for redistributable
runtime components listed in the CUDA Toolkit EULA Attachment A and the cuDNN
EULA (runtime .so/.dll files only), including that:

  - Your use is limited to systems with NVIDIA GPUs where applicable.
  - Redistributable portions are accessed only by the MarvinOS stack.
  - The full CUDA Toolkit / developer tools are not redistributed as a
    standalone product.

Full text: https://docs.nvidia.com/cuda/eula/
cuDNN:     https://docs.nvidia.com/deeplearning/cudnn/latest/reference/eula.html
EOF
  echo "    CUDA redistributable EULA (summary stub) staged"
fi

# nvidia-open debs (Turing+ path) — NVIDIA package closure via the CUDA apt repo.
if [[ "${MARVINOS_OFFLINE_SKIP_NVIDIA_OPEN:-0}" != "1" ]]; then
  echo "    fetching CUDA keyring + nvidia-open dependency debs"
  stage_nvidia_open_debs "${OUT}/nvidia/debs"
fi

# --- Ollama full runtime (bin + lib/ollama/llama-server) ---
# Prefer host install (matches staged models version); always also keep an
# upstream archive when downloadable so AIFS can repair bare-bin plants.
ollama_staged=0
if [[ -x "${MARVINOS_OLLAMA_BIN}" && -x "${MARVINOS_OLLAMA_LIB}/llama-server" ]]; then
  cp -a "${MARVINOS_OLLAMA_BIN}" "${OUT}/ollama/bin/ollama"
  chmod 755 "${OUT}/ollama/bin/ollama"
  rsync -a --delete "${MARVINOS_OLLAMA_LIB}/" "${OUT}/ollama/lib/ollama/"
  chmod 755 "${OUT}/ollama/lib/ollama/llama-server" 2>/dev/null || true
  echo "    ollama binary $(du -h "${OUT}/ollama/bin/ollama" | cut -f1)"
  echo "    ollama lib    $(du -sh "${OUT}/ollama/lib/ollama" | cut -f1)"
  ollama_staged=1
elif [[ -x "${MARVINOS_OLLAMA_BIN}" ]]; then
  echo "    WARN: ${MARVINOS_OLLAMA_BIN} present but ${MARVINOS_OLLAMA_LIB}/llama-server missing" >&2
  echo "    (bare binary is not enough for Ollama ≥0.40 — fetching archive)" >&2
fi
# Upstream asset is now .tar.zst (CUDA amd64). Keep .tgz name as legacy fallback.
if [[ ! -f "${OUT}/ollama/ollama-linux-amd64.tar.zst" && ! -f "${OUT}/ollama/ollama-linux-amd64.tgz" ]]; then
  echo "    fetching ollama-linux-amd64.tar.zst (full runtime archive)"
  curl -fSL --retry 3 -o "${OUT}/ollama/ollama-linux-amd64.tar.zst" \
    "https://github.com/ollama/ollama/releases/latest/download/ollama-linux-amd64.tar.zst" \
    || curl -fSL --retry 3 -o "${OUT}/ollama/ollama-linux-amd64.tar.zst" \
      "https://ollama.com/download/ollama-linux-amd64.tar.zst" \
    || echo "    WARN: could not fetch ollama archive" >&2
fi
if [[ "${ollama_staged}" -eq 0 ]]; then
  if [[ -f "${OUT}/ollama/ollama-linux-amd64.tar.zst" ]] && command -v zstd >/dev/null 2>&1; then
    echo "    unpacking archive into ollama/bin + ollama/lib for prefer-local"
    tmp="$(mktemp -d /tmp/marvinos-ollama-stage.XXXXXX)"
    zstd -d -c "${OUT}/ollama/ollama-linux-amd64.tar.zst" | tar -x -C "${tmp}"
    if [[ -f "${tmp}/bin/ollama" && -x "${tmp}/lib/ollama/llama-server" ]]; then
      install -m 0755 "${tmp}/bin/ollama" "${OUT}/ollama/bin/ollama"
      rsync -a --delete "${tmp}/lib/ollama/" "${OUT}/ollama/lib/ollama/"
      ollama_staged=1
      echo "    ollama from archive: bin=$(du -h "${OUT}/ollama/bin/ollama" | cut -f1) lib=$(du -sh "${OUT}/ollama/lib/ollama" | cut -f1)"
    fi
    rm -rf "${tmp}"
  fi
fi
if [[ "${ollama_staged}" -eq 0 && ! -f "${OUT}/ollama/ollama-linux-amd64.tar.zst" && ! -f "${OUT}/ollama/ollama-linux-amd64.tgz" ]]; then
  echo "error: no complete Ollama runtime staged (need lib/ollama/llama-server or archive)" >&2
  exit 1
fi
if [[ -f "${MARVINOS_AIFS_ROOT}/LICENSE" ]]; then
  : # MIT for ollama fetched separately if needed
fi
curl -fsSL -o "${OUT}/licenses/OLLAMA-MIT.txt" \
  "https://raw.githubusercontent.com/ollama/ollama/main/LICENSE" 2>/dev/null \
  || echo "MIT License — Ollama (see https://github.com/ollama/ollama/blob/main/LICENSE)" \
    >"${OUT}/licenses/OLLAMA-MIT.txt"

# --- Ollama models ---
if [[ ! -d "${MARVINOS_OLLAMA_MODELS_SRC}" ]]; then
  echo "error: Ollama models not found at ${MARVINOS_OLLAMA_MODELS_SRC}" >&2
  echo "  Pull them first: $(printf '%s ' "${MODELS[@]}")" >&2
  exit 1
fi
echo "    copying Ollama models from ${MARVINOS_OLLAMA_MODELS_SRC}"
if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
  sudo rsync -a "${MARVINOS_OLLAMA_MODELS_SRC}/" "${OUT}/ollama/models/"
  sudo chown -R "$(id -u):$(id -g)" "${OUT}/ollama/models"
else
  rsync -a "${MARVINOS_OLLAMA_MODELS_SRC}/" "${OUT}/ollama/models/" || true
fi
printf '%s\n' "${MODELS[@]}" >"${OUT}/ollama/expected-models.txt"
echo "    ollama models $(du -sh "${OUT}/ollama/models" | cut -f1)"

# --- Qdrant ---
echo "    fetching Qdrant ${MARVINOS_QDRANT_VER}"
tmpq="$(mktemp -d /tmp/marvinos-qdrant.XXXXXX)"
if curl -fsSL -o "${tmpq}/qdrant.tgz" \
  "https://github.com/qdrant/qdrant/releases/download/${MARVINOS_QDRANT_VER}/qdrant-x86_64-unknown-linux-musl.tar.gz" \
  || curl -fsSL -o "${tmpq}/qdrant.tgz" \
  "https://github.com/qdrant/qdrant/releases/download/${MARVINOS_QDRANT_VER}/qdrant-x86_64-unknown-linux-gnu.tar.gz"; then
  cp -f "${tmpq}/qdrant.tgz" "${OUT}/qdrant/qdrant-x86_64-unknown-linux-musl.tar.gz"
  tar -xzf "${tmpq}/qdrant.tgz" -C "${tmpq}"
  if [[ -f "${tmpq}/qdrant" ]]; then
    install -m 0755 "${tmpq}/qdrant" "${OUT}/qdrant/qdrant"
  fi
  curl -fsSL -o "${OUT}/licenses/QDRANT-Apache-2.0.txt" \
    "https://raw.githubusercontent.com/qdrant/qdrant/master/LICENSE" 2>/dev/null || true
  echo "    qdrant staged"
else
  echo "    WARN: could not download Qdrant" >&2
fi
rm -rf "${tmpq}"

# --- pip-wheels ---
if [[ "${MARVINOS_OFFLINE_SKIP_PIP:-0}" != "1" ]]; then
  echo "    downloading pip wheels → pip-wheels/"
  AIFS="${MARVINOS_AIFS_ROOT}"
  reqs=()
  for r in \
    "${AIFS}/services/indexer/requirements.txt" \
    "${AIFS}/services/rag_indexer/requirements.txt" \
    "${AIFS}/services/vision_indexer/requirements.txt" \
    "${AIFS}/services/file_api/requirements.txt" \
    "${AIFS}/services/ranker/requirements.txt" \
    "${AIFS}/services/context_builder/requirements.txt"
  do
    [[ -f "${r}" ]] && reqs+=(-r "${r}")
  done
  if command -v pip3 >/dev/null 2>&1 || command -v pip >/dev/null 2>&1; then
    PIP="$(command -v pip3 || command -v pip)"
    # setuptools/wheel/build: odfpy + services/common need build isolation offline
    # piper-tts: bootstrap-venv soft-fails without it, but plant it to avoid network retries
    "${PIP}" download -d "${OUT}/pip-wheels" \
      "${reqs[@]}" \
      "setuptools>=68" \
      wheel \
      build \
      pyproject_hooks \
      piper-tts \
      "faster-whisper>=1.0.0" \
      python-multipart \
      nvidia-cublas-cu12 \
      nvidia-cudnn-cu12 \
      2>&1 | tail -n 5 || echo "    WARN: pip download had errors (continuing)" >&2
    echo "    pip-wheels: $(ls "${OUT}/pip-wheels" 2>/dev/null | wc -l) files ($(du -sh "${OUT}/pip-wheels" | cut -f1))"
  else
    echo "    WARN: no pip — skipping wheel download" >&2
  fi
fi

# --- Vision ONNX ---
echo "    staging vision ONNX from ${MARVINOS_VISION_SRC}"
for f in yunet.onnx sface.onnx clip_vision.onnx; do
  if [[ -f "${MARVINOS_VISION_SRC}/${f}" ]]; then
    cp -a "${MARVINOS_VISION_SRC}/${f}" "${OUT}/vision/"
  else
    echo "    WARN: missing ${MARVINOS_VISION_SRC}/${f}" >&2
  fi
done
# Model licenses (attribution)
curl -fsSL -o "${OUT}/licenses/YuNet-MIT.txt" \
  "https://raw.githubusercontent.com/opencv/opencv_zoo/main/models/face_detection_yunet/LICENSE" 2>/dev/null || true
curl -fsSL -o "${OUT}/licenses/SFace-Apache-2.0.txt" \
  "https://raw.githubusercontent.com/opencv/opencv_zoo/main/models/face_recognition_sface/LICENSE" 2>/dev/null || true
curl -fsSL -o "${OUT}/licenses/CLIP-MIT.txt" \
  "https://raw.githubusercontent.com/openai/CLIP/main/LICENSE" 2>/dev/null || true
echo "    vision $(du -sh "${OUT}/vision" 2>/dev/null | cut -f1)"

# --- Whisper HF cache ---
echo "    staging Whisper cache from ${MARVINOS_WHISPER_SRC}"
if [[ -d "${MARVINOS_WHISPER_SRC}" ]]; then
  mkdir -p "${OUT}/whisper/models--Systran--faster-whisper-small"
  if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    sudo rsync -a "${MARVINOS_WHISPER_SRC}/" "${OUT}/whisper/models--Systran--faster-whisper-small/"
    sudo chown -R "$(id -u):$(id -g)" "${OUT}/whisper"
  else
    rsync -a "${MARVINOS_WHISPER_SRC}/" "${OUT}/whisper/models--Systran--faster-whisper-small/" || true
  fi
  echo "    whisper $(du -sh "${OUT}/whisper" | cut -f1)"
else
  echo "    WARN: whisper cache missing at ${MARVINOS_WHISPER_SRC}" >&2
fi

# --- Piper ---
echo "    copying Piper voices from ${MARVINOS_PIPER_SRC}"
missing_piper=0
for stem in "${PIPER_VOICES[@]}"; do
  if [[ -f "${MARVINOS_PIPER_SRC}/${stem}.onnx" && -f "${MARVINOS_PIPER_SRC}/${stem}.onnx.json" ]]; then
    cp -a "${MARVINOS_PIPER_SRC}/${stem}.onnx" "${MARVINOS_PIPER_SRC}/${stem}.onnx.json" "${OUT}/piper/"
  else
    echo "    WARN: missing ${stem}.onnx[.json] in ${MARVINOS_PIPER_SRC}" >&2
    missing_piper=1
  fi
done
[[ "${missing_piper}" -eq 0 ]] || echo "    (continuing; setup can still fetch missing voices)"
if [[ -f "${MARVINOS_PIPER_SRC}/voices.json" ]]; then
  cp -a "${MARVINOS_PIPER_SRC}/voices.json" "${OUT}/piper/" || true
fi
echo "    piper $(du -sh "${OUT}/piper" | cut -f1)"

# --- MarvinOS AGPL + AS-IS ---
if [[ -f "${MARVINOS_AIFS_ROOT}/LICENSE" ]]; then
  cp -f "${MARVINOS_AIFS_ROOT}/LICENSE" "${OUT}/licenses/AGPLv3.txt"
fi
if [[ -f "${MARVINOS_AIFS_ROOT}/AS-IS.txt" ]]; then
  cp -f "${MARVINOS_AIFS_ROOT}/AS-IS.txt" "${OUT}/licenses/AS-IS.txt"
fi

# Third-party NOTICE index
cat >"${OUT}/licenses/THIRD_PARTY-NOTICES.txt" <<'EOF'
MarvinOS offline bundle — third-party notices
=============================================
See individual files in this directory:
  AGPLv3.txt              — MarvinOS-authored software
  AS-IS.txt               — Hardware/software risk notice
  NVIDIA-Driver-LICENSE.txt
  NVIDIA-CUDA-Redistributable-EULA.txt
  OLLAMA-MIT.txt
  QDRANT-Apache-2.0.txt
  YuNet-MIT.txt
  SFace-Apache-2.0.txt
  CLIP-MIT.txt
Pip wheels retain their own METADATA/LICENSE inside each .whl.
Microcode/firmware: Debian /usr/share/doc/<pkg>/copyright on the installed system.
EOF

cat >"${OUT}/README.txt" <<EOF
MarvinOS offline install bundle
===============================
Calamares (shellprocess@marvinos-offline-bundle) plants this tree so first-boot
setup does not re-download drivers, models, binaries, or pip wheels.

Layout (AIFS offline-bundle-paths.sh):
  nvidia/          .run + debs/
  ollama/          bin/ollama + lib/ollama/ (llama-server required) and/or
                   ollama-linux-amd64.tar.zst + models/
  qdrant/          binary + archive
  pip-wheels/      Python wheels (incl. CUDA 12 Whisper runtimes)
  vision/          ONNX models
  whisper/         faster-whisper-small HF cache
  piper/           voices
  licenses/        EULAs and attribution

NVIDIA: accept Driver + CUDA/cuDNN EULAs on the Calamares license page.
EOF

# Publish onto ISO root (includes.binary)
echo "==> Publishing to ${BINARY_OUT}"
rm -rf "${BINARY_OUT}"
mkdir -p "$(dirname "${BINARY_OUT}")"
cp -a "${OUT}" "${BINARY_OUT}"

# Calamares file:/// EULA targets (live chroot)
EULA_BASE="${ROOT}/config/includes.chroot/usr/share/calamares"
mkdir -p \
  "${EULA_BASE}/nvidia-eula" \
  "${EULA_BASE}/nvidia-cuda-eula" \
  "${EULA_BASE}/marvinos-agpl" \
  "${EULA_BASE}/marvinos-asis"
cp -f "${OUT}/licenses/NVIDIA-Driver-LICENSE.txt" "${EULA_BASE}/nvidia-eula/LICENSE"
cp -f "${OUT}/licenses/NVIDIA-CUDA-Redistributable-EULA.txt" "${EULA_BASE}/nvidia-cuda-eula/LICENSE"
[[ -f "${OUT}/licenses/AGPLv3.txt" ]] && cp -f "${OUT}/licenses/AGPLv3.txt" "${EULA_BASE}/marvinos-agpl/LICENSE"
[[ -f "${OUT}/licenses/AS-IS.txt" ]] && cp -f "${OUT}/licenses/AS-IS.txt" "${EULA_BASE}/marvinos-asis/LICENSE"

# Also ship under /usr/share/marvinos/licenses in chroot for installed systems
LIC_CHROOT="${ROOT}/config/includes.chroot/usr/share/marvinos/licenses"
mkdir -p "${LIC_CHROOT}"
cp -a "${OUT}/licenses/." "${LIC_CHROOT}/"

echo "==> Offline bundle ready: $(du -sh "${BINARY_OUT}" | cut -f1)"
