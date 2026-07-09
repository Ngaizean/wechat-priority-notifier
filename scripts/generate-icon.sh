#!/usr/bin/env bash
# Regenerate AppIcon.icns from assets/icon-src/icon_1024.png.
# Requires Pillow (python3 -m pip install Pillow) and macOS sips + iconutil.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="${ROOT_DIR}/assets/icon-src"
SRC_PNG="${SRC_DIR}/icon_1024.png"
ICONSET="${SRC_DIR}/AppIcon.iconset"
OUTPUT="${SRC_DIR}/AppIcon.icns"

if [[ ! -f "${SRC_PNG}" ]]; then
    # Generate the master PNG with the embedded Python/Pillow script.
    echo "Generating master icon PNG..."
    /usr/bin/python3 "${ROOT_DIR}/scripts/generate-icon-png.py" "${SRC_PNG}"
fi

echo "Building iconset from ${SRC_PNG}..."
rm -rf "${ICONSET}"; mkdir -p "${ICONSET}"

# Standard macOS iconset layout (with @2x Retina variants).
for entry in \
    "icon_16x16.png:16" "icon_16x16@2x.png:32" \
    "icon_32x32.png:32" "icon_32x32@2x.png:64" \
    "icon_128x128.png:128" "icon_128x128@2x.png:256" \
    "icon_256x256.png:256" "icon_256x256@2x.png:512" \
    "icon_512x512.png:512" "icon_512x512@2x.png:1024"; do
    name="${entry%%:*}"; px="${entry##*:}"
    sips -z "${px}" "${px}" "${SRC_PNG}" --out "${ICONSET}/${name}" >/dev/null 2>&1
done

echo "Converting to icns..."
iconutil -c icns "${ICONSET}" -o "${OUTPUT}"
rm -rf "${ICONSET}"

echo "Done: ${OUTPUT}"
