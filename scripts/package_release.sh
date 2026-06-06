#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="SwimPro Audiobook Loader"
VERSION="${1:-0.1.0}"
ZIP_PATH="$ROOT_DIR/dist/SwimPro-Audiobook-Loader-$VERSION-macOS.zip"

"$ROOT_DIR/scripts/build_app.sh"
rm -f "$ZIP_PATH"
ditto -c -k --keepParent "$ROOT_DIR/dist/$APP_NAME.app" "$ZIP_PATH"

echo "Packaged: $ZIP_PATH"
