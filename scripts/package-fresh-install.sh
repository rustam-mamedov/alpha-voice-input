#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
FRESH_DIR="$PROJECT_DIR/dist/Fresh Install"
FRESH_APP="$FRESH_DIR/Alpha Voice Input.app"
INFO_PLIST="$FRESH_APP/Contents/Info.plist"
FRESH_BUNDLE_ID="com.local.AlphaVoiceInput.FreshInstall"

"$PROJECT_DIR/scripts/build.sh"
mkdir -p "$FRESH_DIR"
/usr/bin/ditto "$PROJECT_DIR/dist/Alpha Voice Input.app" "$FRESH_APP"

/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $FRESH_BUNDLE_ID" "$INFO_PLIST"
/usr/libexec/PlistBuddy -c "Add :AlphaKeychainService string $FRESH_BUNDLE_ID" "$INFO_PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :AlphaKeychainService $FRESH_BUNDLE_ID" "$INFO_PLIST"
/usr/libexec/PlistBuddy -c "Add :AlphaApplicationSupportDirectory string Alpha Voice Input Fresh Install" "$INFO_PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Set :AlphaApplicationSupportDirectory Alpha Voice Input Fresh Install" "$INFO_PLIST"

/usr/bin/codesign \
  --force \
  --deep \
  --sign - \
  --requirements="=designated => identifier \"$FRESH_BUNDLE_ID\"" \
  "$FRESH_APP"

echo "Fresh-install app: $FRESH_APP"
