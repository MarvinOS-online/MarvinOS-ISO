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
  [[ "$(find "${root}/nvidia/debs" -maxdepth 1 -name '*.deb' 2>/dev/null | wc -l)" -ge 5 ]] || return 1
  [[ -f "${root}/licenses/NVIDIA-Driver-LICENSE.txt" ]] || return 1
  return 0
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

# nvidia-open debs (Turing+ path) — full closure via CUDA apt repo (or curl Packages)
if [[ "${MARVINOS_OFFLINE_SKIP_NVIDIA_OPEN:-0}" != "1" ]]; then
  echo "    fetching CUDA keyring + nvidia-open dependency debs"
  (
    set +e
    cd "${OUT}/nvidia/debs"
    curl -fsSL -o cuda-keyring_1.1-1_all.deb \
      "https://developer.download.nvidia.com/compute/cuda/repos/debian13/x86_64/cuda-keyring_1.1-1_all.deb" \
      || curl -fsSL -o cuda-keyring_1.1-1_all.deb \
      "https://developer.download.nvidia.com/compute/cuda/repos/debian12/x86_64/cuda-keyring_1.1-1_all.deb" \
      || true
    if [[ -f cuda-keyring_1.1-1_all.deb ]]; then
      sudo dpkg -i "./cuda-keyring_1.1-1_all.deb" >/dev/null 2>&1 || true
      sudo apt-get update -qq >/dev/null 2>&1 || true
    fi
    # CUDA repo packages often have Pin-Priority -1 → Candidate:(none). Force versions.
    mapfile -t NV_PKGS < <(
      apt-cache madison nvidia-open 2>/dev/null | awk '{print $1"="$3}' | head -1
      for p in nvidia-open nvidia-driver nvidia-kernel-open-dkms nvidia-kernel-dkms \
        nvidia-driver-cuda nvidia-utils libnvidia-gl libnvidia-compute \
        libnvidia-encode libnvidia-decode libnvidia-fbc1 libnvidia-cfg1 \
        libnvidia-ml1 libnvidia-egl-wayland1 libnvidia-gpucomp \
        nvidia-firmware xserver-xorg-video-nvidia nvidia-modprobe \
        nvidia-persistenced nvidia-settings cuda-keyring; do
        apt-cache madison "$p" 2>/dev/null | awk -v p="$p" 'NR==1 {print p"="$3}'
      done
    )
    # shellcheck disable=SC2086
    if ((${#NV_PKGS[@]})); then
      apt-get download ${NV_PKGS[*]} 2>/dev/null || true
    fi
    # Recursive depends (best-effort)
    if command -v apt-rdepends >/dev/null 2>&1; then
      deps="$(apt-rdepends nvidia-open 2>/dev/null | grep -E '^[a-zA-Z0-9][a-zA-Z0-9+._-]+$' | tr '\n' ' ')"
      # shellcheck disable=SC2086
      [[ -n "${deps}" ]] && apt-get download ${deps} 2>/dev/null || true
    fi
    # Fallback: scrape CUDA repo Packages for nvidia-open_* and sibling debs
    if [[ "$(find . -maxdepth 1 -name 'nvidia-open_*.deb' | wc -l)" -eq 0 ]]; then
      for suite in debian13 debian12; do
        base="https://developer.download.nvidia.com/compute/cuda/repos/${suite}/x86_64"
        pkgs_idx="$(mktemp)"
        if curl -fsSL -o "${pkgs_idx}" "${base}/Packages" || curl -fsSL -o "${pkgs_idx}" "${base}/Packages.gz"; then
          if file "${pkgs_idx}" | grep -qi gzip; then
            gzip -dc "${pkgs_idx}" >"${pkgs_idx}.txt" 2>/dev/null || true
            mv -f "${pkgs_idx}.txt" "${pkgs_idx}" 2>/dev/null || true
          fi
          # Download every Filename under Package: nvidia-* (bounded)
          awk -v base="${base}" '
            /^Package: / {pkg=$2}
            /^Filename: / {
              if (pkg ~ /^nvidia/ || pkg ~ /^libnvidia/ || pkg == "cuda-keyring") {
                print base "/" $2
              }
            }
          ' "${pkgs_idx}" | sort -u | head -n 80 | while read -r url; do
            bn="$(basename "${url}")"
            [[ -f "${bn}" ]] && continue
            curl -fsSL -o "${bn}.part" "${url}" && mv -f "${bn}.part" "${bn}" || rm -f "${bn}.part"
          done
          rm -f "${pkgs_idx}"
          break
        fi
      done
    fi
  ) || true
  echo "    nvidia/debs: $(ls "${OUT}/nvidia/debs" 2>/dev/null | wc -l) files ($(du -sh "${OUT}/nvidia/debs" 2>/dev/null | cut -f1))"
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
