#!/usr/bin/env bash
set -euo pipefail

OWNER="KapustinKirill"
REPO="swimpro-audiobook-loader"
APP_NAME="SwimPro Audiobook Loader.app"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

echo "Downloading latest $APP_NAME release..."
ASSET_URL="$(
  curl -fsSL "https://api.github.com/repos/$OWNER/$REPO/releases/latest" |
    /usr/bin/python3 -c 'import json,sys; data=json.load(sys.stdin); print(next(a["browser_download_url"] for a in data["assets"] if a["name"].endswith(".zip")))'
)"

curl -fL "$ASSET_URL" -o "$TMP_DIR/app.zip"
ditto -x -k "$TMP_DIR/app.zip" "$TMP_DIR"

if [ ! -d "$TMP_DIR/$APP_NAME" ]; then
  echo "Installer error: $APP_NAME was not found in the downloaded archive." >&2
  exit 1
fi

echo "Installing to $INSTALL_DIR..."
SUDO=()
if [ ! -w "$INSTALL_DIR" ]; then
  SUDO=(sudo)
fi

"${SUDO[@]}" rm -rf "$INSTALL_DIR/$APP_NAME"
"${SUDO[@]}" cp -R "$TMP_DIR/$APP_NAME" "$INSTALL_DIR/"
"${SUDO[@]}" xattr -dr com.apple.quarantine "$INSTALL_DIR/$APP_NAME" 2>/dev/null || true

echo "Installed: $INSTALL_DIR/$APP_NAME"
open "$INSTALL_DIR/$APP_NAME"
