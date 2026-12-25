#!/bin/zsh
# Checks formatting with the swift-format that ships with Xcode. Pass --fix to rewrite the files.
set -euo pipefail

cd "${0:A:h:h}"
if [[ "${1:-}" == "--fix" ]]; then
  xcrun swift-format format --in-place --parallel --recursive Sources Tests
fi
xcrun swift-format lint --strict --parallel --recursive Sources Tests
