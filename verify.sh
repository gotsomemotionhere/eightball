#!/bin/sh
# Verify the release downloads after checking out the repository.
set -eu
cd "$(dirname "$0")/downloads"
if command -v sha256sum >/dev/null 2>&1; then
  sha256sum -c ../SHA256SUMS
else
  shasum -a 256 -c ../SHA256SUMS
fi
for file in ./*.zip; do unzip -tq "$file"; done
pet=Eightball-Codex-Pet.zip
test "$(unzip -Z1 "$pet")" = "$(printf '%s\n' eightball/pet.json eightball/spritesheet.png)"
unzip -p "$pet" eightball/pet.json | cmp - ../pet/pet.json
test "$(unzip -Z1 Eightball-Shuffle.zip)" = Shuffle.html
if [ "$(uname -s)" = Darwin ]; then
  hdiutil verify -quiet Eightball.dmg
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  ditto -x -k Eightball-macOS-arm64.zip "$tmp"
  codesign --verify --deep --strict "$tmp/Eightball.app"
fi
echo 'Package checks passed.'
