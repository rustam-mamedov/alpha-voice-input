#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
cd "$PROJECT_DIR"

APP="dist/Alpha Voice Input.app"

xcodebuild \
  -project AlphaVoiceInput.xcodeproj \
  -scheme AlphaVoiceInput \
  -configuration Release \
  -destination "generic/platform=macOS" \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGN_STYLE=Manual \
  build

mkdir -p dist
rm -rf "$APP"
ditto "build/DerivedData/Build/Products/Release/Alpha Voice Input.app" "$APP"

# An ad-hoc signature has no stable identity, so macOS would forget the granted permissions after
# every update. This requirement keeps them, at a price described in docs/distribution.md.
codesign \
  --force \
  --sign - \
  --requirements='=designated => identifier "com.local.OpenAIVoiceInput"' \
  "$APP"
echo "Built: $PROJECT_DIR/$APP"
