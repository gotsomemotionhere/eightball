#!/bin/bash
# Rebuild the portable idle, running and review strips with the Mac app's renderer.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
cache="${SWIFT_MODULE_CACHE:-$PWD/build/modules}"
mkdir -p "$cache"
swiftc -swift-version 6 -target arm64-apple-macosx13.0 -module-cache-path "$cache" \
    -O -whole-module-optimization ../mac/LensRenderer.swift ../mac/Wishes.swift Render.swift -o build/Render
build/Render
