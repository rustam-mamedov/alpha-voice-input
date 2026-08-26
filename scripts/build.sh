#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
cd "$PROJECT_DIR"

xcodegen generate
xcodebuild \
  -project OpenAIVoiceInput.xcodeproj \
  -scheme OpenAIVoiceInput \
  -configuration Release \
  -derivedDataPath build/DerivedData \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGN_STYLE=Manual \
  build

mkdir -p dist
ditto "build/DerivedData/Build/Products/Release/Alpha Voice Input.app" "dist/Alpha Voice Input.app"
codesign \
  --force \
  --deep \
  --sign - \
  --requirements='=designated => identifier "com.local.OpenAIVoiceInput"' \
  "dist/Alpha Voice Input.app"
echo "Built: $PROJECT_DIR/dist/Alpha Voice Input.app"
