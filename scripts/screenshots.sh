#!/bin/zsh
# Redraws docs/images from the real views with invented data.
# Needs a Mac with a GPU, plus: brew install ffmpeg webp
set -euo pipefail

PROJECT_DIR="${0:A:h:h}"
IMAGES="$PROJECT_DIR/docs/images"
FRAMES="$(mktemp -d)"
trap 'rm -rf "$FRAMES"' EXIT
cd "$PROJECT_DIR"

TEST_RUNNER_SCREENSHOT_DIRECTORY="$FRAMES" xcodebuild \
  -project AlphaVoiceInput.xcodeproj \
  -scheme AlphaVoiceInput \
  -destination "platform=macOS" \
  -derivedDataPath build/TestDerivedData \
  -only-testing:AlphaVoiceInputTests/ScreenshotTests \
  -quiet \
  test

mkdir -p "$IMAGES"
for name in history usage-insights settings onboarding-4; do
  for theme in light dark; do
    cwebp -quiet -q 90 -m 6 "$FRAMES/$name-$theme.png" -o "$IMAGES/$name-$theme.webp"
  done
done

# The overlay has a soft glow, so each theme gets its own copy on GitHub's page colour.
overlay() {
  local theme="$1" colour="$2" flat="$FRAMES/overlay-$1"
  mkdir "$flat"
  ffmpeg -loglevel error -framerate 20 -i "$FRAMES/overlay-%03d.png" \
    -f lavfi -i "color=c=0x${colour}:s=960x408:r=20" \
    -filter_complex "[1][0]overlay=shortest=1:format=gbrp,crop=960:350:0:20,format=rgb24" \
    "$flat/%03d.png"
  # Key frames only: smaller deltas leave coloured blocks in the glow.
  img2webp -loop 0 -kmin 0 -kmax 1 -lossy -q 50 -m 6 -d 50 "$flat"/*.png -o "$IMAGES/overlay-$theme.webp" >/dev/null
}
overlay light ffffff & light=$!
overlay dark 0d1117 & dark=$!
wait $light
wait $dark

ls -lh "$IMAGES"
