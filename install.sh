#!/usr/bin/env bash
# One-line macOS installer for Koi Wallpaper.
# Downloads the latest GitHub Release (or builds from source if none is published yet),
# installs Koi Wallpaper.app into /Applications, removes the quarantine flag, and opens it.
set -euo pipefail

REPO="esoteric-frog/ascii-koi-wallpaper"
APP_NAME="Koi Wallpaper.app"
INSTALL_DIR="/Applications"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: Koi Wallpaper runs on macOS 14 or later." >&2
  exit 1
fi

MAJOR_VER="$(sw_vers -productVersion | cut -d. -f1)"
if [[ "$MAJOR_VER" -lt 14 ]]; then
  echo "Error: macOS 14 (Sonoma) or later is required (found $(sw_vers -productVersion))." >&2
  exit 1
fi

ZIP_URL="https://github.com/${REPO}/releases/latest/download/Koi-Wallpaper.zip"
echo "Checking latest release for ${REPO}..."

if curl -fsSLI "$ZIP_URL" >/dev/null 2>&1; then
  echo "Downloading ${APP_NAME}..."
  curl -fsSL "$ZIP_URL" -o "${TMP_DIR}/Koi-Wallpaper.zip"
  ditto -x -k "${TMP_DIR}/Koi-Wallpaper.zip" "${TMP_DIR}/extract"
  SRC_APP="${TMP_DIR}/extract/${APP_NAME}"
else
  echo "No prebuilt release found yet. Building from source (requires Xcode Command Line Tools)..."
  git clone --depth 1 "https://github.com/${REPO}.git" "${TMP_DIR}/src"
  (cd "${TMP_DIR}/src" && ./app/build.sh)
  SRC_APP="${TMP_DIR}/src/${APP_NAME}"
fi

if [[ ! -d "$SRC_APP" ]]; then
  echo "Error: Could not locate built ${APP_NAME}." >&2
  exit 1
fi

# Stop a running instance cleanly before replacing the bundle.
if OLD_PID="$(pgrep -x KoiWallpaper 2>/dev/null || true)" && [[ -n "$OLD_PID" ]]; then
  kill -TERM "$OLD_PID" 2>/dev/null || true
  sleep 1
fi

echo "Installing to ${INSTALL_DIR}/${APP_NAME}..."
rm -rf "${INSTALL_DIR}/${APP_NAME}"
ditto "$SRC_APP" "${INSTALL_DIR}/${APP_NAME}"
xattr -dr com.apple.quarantine "${INSTALL_DIR}/${APP_NAME}" 2>/dev/null || true

echo "Launching ${APP_NAME}..."
open "${INSTALL_DIR}/${APP_NAME}"
echo "Done! Look for the koi icon in your menu bar."
