#!/bin/zsh
# Builds a copy with its own identity, to try the first launch without touching an installed app.
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
FRESH_DIR="$PROJECT_DIR/dist/Fresh Install"
FRESH_APP="$FRESH_DIR/Alpha Voice Input.app"
INFO_PLIST="$FRESH_APP/Contents/Info.plist"
FRESH_BUNDLE_ID="com.local.AlphaVoiceInput.FreshInstall"

"$PROJECT_DIR/scripts/build.sh"
rm -rf "$FRESH_APP"
mkdir -p "$FRESH_DIR"
/usr/bin/ditto "$PROJECT_DIR/dist/Alpha Voice Input.app" "$FRESH_APP"

plist_set() { /usr/libexec/PlistBuddy -c "Set :$1 $2" "$INFO_PLIST"; }
plist_set CFBundleIdentifier "$FRESH_BUNDLE_ID"
plist_set CFBundleDisplayName "Alpha Voice Input Fresh Install"
plist_set AlphaKeychainService "$FRESH_BUNDLE_ID"
plist_set AlphaApplicationSupportDirectory "Alpha Voice Input Fresh Install"

/usr/bin/codesign \
  --force \
  --sign - \
  --requirements="=designated => identifier \"$FRESH_BUNDLE_ID\"" \
  "$FRESH_APP"

echo "Fresh-install app: $FRESH_APP"
