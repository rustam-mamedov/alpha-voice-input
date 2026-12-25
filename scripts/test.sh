#!/bin/zsh
# Runs the unit tests in a Debug build, which has its own identity, settings and history.
set -euo pipefail

cd "${0:A:h:h}"
xcodebuild \
  -project AlphaVoiceInput.xcodeproj \
  -scheme AlphaVoiceInput \
  -configuration Debug \
  -destination "platform=macOS" \
  -derivedDataPath build/TestDerivedData \
  test
