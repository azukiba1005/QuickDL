#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
DIST_DIR="${SCRIPT_DIR}/dist"
CHROME_DIR="${DIST_DIR}/chrome"
FIREFOX_DIR="${DIST_DIR}/firefox"

rm -rf "${DIST_DIR}"
mkdir -p "${CHROME_DIR}/icons" "${FIREFOX_DIR}/icons"

CORE_FILES=(
  "shared.js"
  "cookies.js"
  "background.js"
  "styles.css"
  "popup.html"
  "popup.js"
  "options.html"
  "options.js"
  "launcher.html"
  "launcher.js"
)

for f in "${CORE_FILES[@]}"; do
  cp "${SCRIPT_DIR}/${f}" "${CHROME_DIR}/${f}"
  cp "${SCRIPT_DIR}/${f}" "${FIREFOX_DIR}/${f}"
done

cp "${SCRIPT_DIR}/icons/"*.png "${CHROME_DIR}/icons/"
cp "${SCRIPT_DIR}/icons/"*.png "${FIREFOX_DIR}/icons/"

cp "${SCRIPT_DIR}/manifests/manifest.chrome.json" "${CHROME_DIR}/manifest.json"
cp "${SCRIPT_DIR}/manifests/manifest.firefox.json" "${FIREFOX_DIR}/manifest.json"

(cd "${CHROME_DIR}" && /usr/bin/zip -qr "${DIST_DIR}/quickdl-chrome.zip" .)
(cd "${FIREFOX_DIR}" && /usr/bin/zip -qr "${DIST_DIR}/quickdl-firefox.zip" .)

echo "Built Chrome extension  -> ${CHROME_DIR} (${DIST_DIR}/quickdl-chrome.zip)"
echo "Built Firefox extension -> ${FIREFOX_DIR} (${DIST_DIR}/quickdl-firefox.zip)"
