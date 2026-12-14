#!/usr/bin/env bash
# Install Nerd Fonts (Mono variants) and MesloLGS NF (Powerlevel10k) during image build.
# Downloads run concurrently with strict pinned SHA256 verification.
# Font cache and SELinux contexts are refreshed once after all font scripts run.
set -euo pipefail

readonly E_DOWNLOAD=1
readonly E_CHECKSUM=2
readonly E_EXTRACT=3
readonly E_VERIFY=4

TEMP_DIR=$(mktemp -d)
trap 'rm -rf "${TEMP_DIR}"' EXIT

readonly NF_VERSION="v3.4.0"
readonly NF_BASE_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/${NF_VERSION}"
readonly FONT_BASE_DIR="/usr/share/fonts/nerd-fonts"
mkdir -p "${FONT_BASE_DIR}"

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

readonly P10K_COMMIT="145eb9fbc2f42ee408dacd9b22d8e6e0e553f83d"
readonly MESLO_BASE_URL="https://raw.githubusercontent.com/romkatv/powerlevel10k-media/${P10K_COMMIT}"
readonly MESLO_DIR="${FONT_BASE_DIR}/meslolgs-nf"
mkdir -p "${MESLO_DIR}"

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

echo "Downloading Nerd Fonts (${NF_VERSION}) and MesloLGS NF concurrently..."
declare -A DOWNLOAD_PIDS=()

for font_name in "${NERD_FONT_ORDER[@]}"; do
  curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 300 \
    -o "${TEMP_DIR}/${font_name}.zip" "${NF_BASE_URL}/${font_name}.zip" &
  DOWNLOAD_PIDS["${font_name}.zip"]=$!
done

for font in "${MESLO_FILES[@]}"; do
  curl -fsSL --retry 3 --retry-delay 5 --retry-all-errors --connect-timeout 15 --max-time 60 \
    -o "${MESLO_DIR}/${font}" "${MESLO_BASE_URL}/${font// /%20}" &
  DOWNLOAD_PIDS["${font}"]=$!
done

download_failed=0
for label in "${!DOWNLOAD_PIDS[@]}"; do
  if ! wait "${DOWNLOAD_PIDS[${label}]}"; then
    echo "ERROR: Failed to download ${label}" >&2
    download_failed=1
  fi
done
(( download_failed == 0 )) || exit ${E_DOWNLOAD}

echo "Verifying checksums and extracting Nerd Fonts (Mono variants)..."
for font_name in "${NERD_FONT_ORDER[@]}"; do
  font_dir="${FONT_BASE_DIR}/${NERD_FONT_DIRS[${font_name}]}"
  zip_path="${TEMP_DIR}/${font_name}.zip"

  if ! echo "${NERD_FONT_SHA256[${font_name}]}  ${zip_path}" | sha256sum -c -; then
    echo "ERROR: Checksum mismatch for ${font_name}.zip" >&2
    exit ${E_CHECKSUM}
  fi

  mkdir -p "${font_dir}"
  # Mono variants only: regular and Propo variants triple the footprint
  if ! unzip -q -o "${zip_path}" '*NerdFontMono-*' -d "${font_dir}"; then
    echo "ERROR: Failed to extract ${font_name}.zip" >&2
    exit ${E_EXTRACT}
  fi
  rm -f "${zip_path}"

  shopt -s nullglob
  extracted=("${font_dir}"/*.ttf "${font_dir}"/*.otf)
  shopt -u nullglob
  if (( ${#extracted[@]} == 0 )); then
    echo "ERROR: No font files extracted for ${font_name} in ${font_dir}" >&2
    exit ${E_VERIFY}
  fi
  echo "  Installed ${font_name} (${#extracted[@]} files)"
done

echo "Verifying MesloLGS NF checksums..."
for font in "${MESLO_FILES[@]}"; do
  dest="${MESLO_DIR}/${font}"
  if ! echo "${MESLO_SHA256[${font}]}  ${dest}" | sha256sum -c -; then
    echo "ERROR: Checksum mismatch for ${font}" >&2
    exit ${E_CHECKSUM}
  fi
done

echo "Nerd Fonts and MesloLGS NF installed and verified"
