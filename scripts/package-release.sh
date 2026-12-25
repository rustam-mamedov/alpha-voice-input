#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
SHARE_DIR="$PROJECT_DIR/dist/Share"
APP_NAME="Alpha Voice Input.app"

"$PROJECT_DIR/scripts/build.sh"

SOURCE_APP="$PROJECT_DIR/dist/$APP_NAME"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SOURCE_APP/Contents/Info.plist")"
ZIP_NAME="Alpha-Voice-Input-$VERSION-macOS.zip"
ZIP_PATH="$SHARE_DIR/$ZIP_NAME"
ZIP_TEMP="$ZIP_PATH.tmp"

rm -rf "$SHARE_DIR/$APP_NAME"
mkdir -p "$SHARE_DIR"
/usr/bin/ditto "$SOURCE_APP" "$SHARE_DIR/$APP_NAME"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$SHARE_DIR/$APP_NAME"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$SHARE_DIR/$APP_NAME" "$ZIP_TEMP"
/bin/mv "$ZIP_TEMP" "$ZIP_PATH"

(
  cd "$SHARE_DIR"
  /usr/bin/shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256"
)

echo "Release ZIP: $ZIP_PATH"
echo "Checksum:   $ZIP_PATH.sha256"
