#!/usr/bin/env bash
# Install Microsoft Core Fonts (direct HTTPS + cabextract), Nerd Fonts (Mono
# variants), and MesloLGS NF (Powerlevel10k) concurrently with strict pinned
# SHA256 verification, then refresh SELinux contexts and fontconfig once.
set -euo pipefail

readonly E_DOWNLOAD=1
readonly E_CHECKSUM=2
readonly E_EXTRACT=3
readonly E_VERIFY=4

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

readonly CURL_ARGS=(
  -fsSL
  --retry 3
  --retry-delay 5
  --retry-all-errors
  --connect-timeout 15
)

# --- Microsoft Core Fonts (Core + ClearType + Tahoma, 54 TTFs) ---
readonly MS_FONT_DIR="/usr/share/fonts/msttcore"
readonly MS_CORE_URL="https://downloads.sourceforge.net/corefonts"
readonly MS_UPDATE_URL="https://downloads.sourceforge.net/mscorefonts2"

readonly MS_CORE_FILES=(
  "andale32.exe"
  "arialb32.exe"
  "comic32.exe"
  "courie32.exe"
  "georgi32.exe"
  "impact32.exe"
  "webdin32.exe"
  "wd97vwr32.exe"
)
readonly MS_UPDATE_FILES=(
  "EUupdate.EXE"
  "PowerPointViewer.exe"
)
declare -A MS_SHA256=(
  ["andale32.exe"]="0524fe42951adc3a7eb870e32f0920313c71f170c859b5f770d82b4ee111e970"
  ["arialb32.exe"]="a425f0ffb6a1a5ede5b979ed6177f4f4f4fdef6ae7c302a7b7720ef332fec0a8"
  ["comic32.exe"]="9c6df3feefde26d4e41d4a4fe5db2a89f9123a772594d7f59afd062625cd204e"
  ["courie32.exe"]="bb511d861655dde879ae552eb86b134d6fae67cb58502e6ff73ec5d9151f3384"
  ["georgi32.exe"]="2c2c7dcda6606ea5cf08918fb7cd3f3359e9e84338dc690013f20cd42e930301"
  ["impact32.exe"]="6061ef3b7401d9642f5dfdb5f2b376aa14663f6275e60a51207ad4facf2fccfb"
  ["webdin32.exe"]="64595b5abc1080fba8610c5c34fab5863408e806aafe84653ca8575bed17d75a"
  ["wd97vwr32.exe"]="f61126a6d17b2d126a7f31b142504dce4934f7989c55f1c13c6477b3fe80b3d2"
  ["EUupdate.EXE"]="464dd2cd5f09f489f9ac86ea7790b7b8548fc4e46d9f889b68d2cdce47e09ea8"
  ["PowerPointViewer.exe"]="c4e753548d3092ffd7dd3849105e0a26d9b5a1afe46e6e667fe7c6887893701f"
)

# --- Nerd Fonts (Mono variants) ---
readonly NF_VERSION="v3.4.0"
readonly NF_BASE_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/${NF_VERSION}"
readonly NF_BASE_DIR="/usr/share/fonts/nerd-fonts"

readonly NERD_FONT_ORDER=("CascadiaCode" "Hack" "Iosevka" "SourceCodePro")
declare -A NERD_FONT_DIRS=(
  ["CascadiaCode"]="cascadia-code"
  ["Hack"]="hack"
  ["Iosevka"]="iosevka"
  ["SourceCodePro"]="source-code-pro"
)
declare -A NERD_FONT_SHA256=(
  ["CascadiaCode"]="8d80993351a0a6b69a998e5c72060b7200c4f1af1f32b3ad4d8cad27c245940e"
  ["Hack"]="8ca33a60c791392d872b80d26c42f2bfa914a480f9eb2d7516d9f84373c36897"
  ["Iosevka"]="51c7eebb8f933cc3d10c718a191317e7f028c2c7f0fc7e6f5c699655a797e02f"
  ["SourceCodePro"]="f8abc5576d1761b8c2a7c03aaff54a692af109f12f2cde641320c8d2f4c5ad53"
)

# --- MesloLGS NF (Powerlevel10k) ---
readonly P10K_COMMIT="145eb9fbc2f42ee408dacd9b22d8e6e0e553f83d"
readonly MESLO_BASE_URL="https://raw.githubusercontent.com/romkatv/powerlevel10k-media/${P10K_COMMIT}"
readonly MESLO_DIR="${NF_BASE_DIR}/meslolgs-nf"

readonly MESLO_FILES=(
  "MesloLGS NF Regular.ttf"
  "MesloLGS NF Bold.ttf"
  "MesloLGS NF Italic.ttf"
  "MesloLGS NF Bold Italic.ttf"
)
declare -A MESLO_SHA256=(
  ["MesloLGS NF Regular.ttf"]="d97946186e97f8d7c0139e8983abf40a1d2d086924f2c5dbf1c29bd8f2c6e57d"
  ["MesloLGS NF Bold.ttf"]="b6c0199cf7c7483c8343ea020658925e6de0aeb318b89908152fcb4d19226003"
  ["MesloLGS NF Italic.ttf"]="6f357bcbe2597704e157a915625928bca38364a89c22a4ac36e7a116dcd392ef"
  ["MesloLGS NF Bold Italic.ttf"]="56b4131adecec052c4b324efb818dd326d586dbc316fc68f98f1cae2eb8d1220"
)

mkdir -p "${TEMP_DIR}/ms" "${TEMP_DIR}/nf" "${TEMP_DIR}/meslo"

echo "install-fonts: downloading MS Core Fonts, Nerd Fonts (${NF_VERSION}), and MesloLGS NF concurrently..."
declare -A DOWNLOAD_PIDS=()

for cab in "${MS_CORE_FILES[@]}"; do
  curl "${CURL_ARGS[@]}" --max-time 120 -o "${TEMP_DIR}/ms/${cab}" "${MS_CORE_URL}/${cab}" &
  DOWNLOAD_PIDS["${cab}"]=$!
done

for cab in "${MS_UPDATE_FILES[@]}"; do
  curl "${CURL_ARGS[@]}" --max-time 120 -o "${TEMP_DIR}/ms/${cab}" "${MS_UPDATE_URL}/${cab}" &
  DOWNLOAD_PIDS["${cab}"]=$!
done

for font_name in "${NERD_FONT_ORDER[@]}"; do
  curl "${CURL_ARGS[@]}" --max-time 300 -o "${TEMP_DIR}/nf/${font_name}.zip" "${NF_BASE_URL}/${font_name}.zip" &
  DOWNLOAD_PIDS["${font_name}.zip"]=$!
done

for font in "${MESLO_FILES[@]}"; do
  curl "${CURL_ARGS[@]}" --max-time 60 -o "${TEMP_DIR}/meslo/${font}" "${MESLO_BASE_URL}/${font// /%20}" &
  DOWNLOAD_PIDS["${font}"]=$!
done

download_failed=0
for label in "${!DOWNLOAD_PIDS[@]}"; do
  if ! wait "${DOWNLOAD_PIDS[${label}]}"; then
    echo "install-fonts: ERROR: failed to download ${label}" >&2
    download_failed=1
  fi
done
(( download_failed == 0 )) || exit ${E_DOWNLOAD}

# --- Verify and extract Microsoft Core Fonts ---
echo "install-fonts: verifying and extracting Microsoft Core Fonts..."
install -d "${MS_FONT_DIR}"
for cab in "${MS_CORE_FILES[@]}" "${MS_UPDATE_FILES[@]}"; do
  cab_path="${TEMP_DIR}/ms/${cab}"
  if ! echo "${MS_SHA256[${cab}]}  ${cab_path}" | sha256sum -c -; then
    echo "install-fonts: ERROR: checksum mismatch for ${cab}" >&2
    exit ${E_CHECKSUM}
  fi

  case "${cab}" in
    wd97vwr32.exe)
      cabextract --lowercase -q -F 'viewer1.cab' -d "${TEMP_DIR}/ms" "${cab_path}" || exit ${E_EXTRACT}
      cabextract --lowercase -q -F '*.ttf' -d "${MS_FONT_DIR}" "${TEMP_DIR}/ms/viewer1.cab" || exit ${E_EXTRACT}
      rm -f "${TEMP_DIR}/ms/viewer1.cab"
      ;;
    PowerPointViewer.exe)
      cabextract --lowercase -q -F 'ppviewer.cab' -d "${TEMP_DIR}/ms" "${cab_path}" || exit ${E_EXTRACT}
      cabextract --lowercase -q -F '*.ttf' -d "${MS_FONT_DIR}" "${TEMP_DIR}/ms/ppviewer.cab" || exit ${E_EXTRACT}
      rm -f "${TEMP_DIR}/ms/ppviewer.cab"
      ;;
    *)
      cabextract --lowercase -q -F '*.ttf' -d "${MS_FONT_DIR}" "${cab_path}" || exit ${E_EXTRACT}
      ;;
  esac
  rm -f "${cab_path}"
done

shopt -s nullglob
ms_ttfs=("${MS_FONT_DIR}"/*.ttf)
shopt -u nullglob
if (( ${#ms_ttfs[@]} < 50 )); then
  echo "install-fonts: ERROR: expected >=50 MS Core Fonts in ${MS_FONT_DIR}, found ${#ms_ttfs[@]}" >&2
  exit ${E_VERIFY}
fi
chmod 0644 "${ms_ttfs[@]}"
for required_font in arial.ttf times.ttf cour.ttf calibri.ttf tahoma.ttf; do
  if [[ ! -s "${MS_FONT_DIR}/${required_font}" ]]; then
    echo "install-fonts: ERROR: missing expected font ${MS_FONT_DIR}/${required_font}" >&2
    exit ${E_VERIFY}
  fi
done
echo "  Installed Microsoft Core Fonts (${#ms_ttfs[@]} files)"

# --- Verify and extract Nerd Fonts (Mono variants only) ---
echo "install-fonts: verifying and extracting Nerd Fonts (Mono variants)..."
install -d "${NF_BASE_DIR}"
for font_name in "${NERD_FONT_ORDER[@]}"; do
  font_dir="${NF_BASE_DIR}/${NERD_FONT_DIRS[${font_name}]}"
  zip_path="${TEMP_DIR}/nf/${font_name}.zip"

  if ! echo "${NERD_FONT_SHA256[${font_name}]}  ${zip_path}" | sha256sum -c -; then
    echo "install-fonts: ERROR: checksum mismatch for ${font_name}.zip" >&2
    exit ${E_CHECKSUM}
  fi

  install -d "${font_dir}"
  # Mono variants only: regular and Propo variants triple the footprint
  if ! unzip -q -o "${zip_path}" '*NerdFontMono-*' -d "${font_dir}"; then
    echo "install-fonts: ERROR: failed to extract ${font_name}.zip" >&2
    exit ${E_EXTRACT}
  fi
  rm -f "${zip_path}"

  shopt -s nullglob
  extracted=("${font_dir}"/*.ttf "${font_dir}"/*.otf)
  shopt -u nullglob
  if (( ${#extracted[@]} == 0 )); then
    echo "install-fonts: ERROR: no font files extracted for ${font_name} in ${font_dir}" >&2
    exit ${E_VERIFY}
  fi
  chmod 0644 "${extracted[@]}"
  echo "  Installed ${font_name} (${#extracted[@]} files)"
done

# --- Verify and install MesloLGS NF ---
echo "install-fonts: verifying and installing MesloLGS NF..."
install -d "${MESLO_DIR}"
for font in "${MESLO_FILES[@]}"; do
  src="${TEMP_DIR}/meslo/${font}"
  if ! echo "${MESLO_SHA256[${font}]}  ${src}" | sha256sum -c -; then
    echo "install-fonts: ERROR: checksum mismatch for ${font}" >&2
    exit ${E_CHECKSUM}
  fi
  install -pm 0644 "${src}" "${MESLO_DIR}/${font}"
done

# Relabel only the directories we added so base-image fonts are not copied up
if command -v restorecon >/dev/null 2>&1; then
  restorecon -R "${MS_FONT_DIR}" "${NF_BASE_DIR}"
fi
fc-cache -f

echo "install-fonts: all fonts installed, verified, and cached"
