#!/bin/bash
# Build and check the app without opening it or accessing a Codex installation.
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 1 || ( $# -eq 1 && ${1:-} != --install ) ]]; then
    echo "Usage: bash mac/build.sh [--install]" >&2
    exit 2
fi
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo "Build on an Apple Silicon Mac in a native arm64 shell." >&2
    exit 1
fi
if [[ ${1:-} == --install ]]; then
    if [[ $EUID == 0 || "$HOME" != /* || "$HOME" == / || -L "$HOME" || ! -d "$HOME" ]]; then
        echo "Install as a regular user with a local home directory." >&2
        exit 1
    fi
    apps="$HOME/Applications"
    if [[ -L "$apps" || ( -e "$apps" && ! -d "$apps" ) ]]; then
        echo "Expected a regular Applications folder in your home directory." >&2
        exit 1
    fi
    for existing in "$apps/Eightball.app" /Applications/Eightball.app; do
        if [[ -e "$existing" || -L "$existing" ]]; then
            echo "Already present at $existing. Nothing was replaced." >&2
            exit 1
        fi
    done
fi
if [[ -L build ]]; then
    echo "Refusing to build through a symlink." >&2
    exit 1
fi
mkdir -p build
cache="${SWIFT_MODULE_CACHE:-$PWD/build/modules}"
mkdir -p "$cache"
scratch=$(mktemp -d "$PWD/build/package.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT

# Compile tests and both executables with the same size optimizations.
flags=(-swift-version 6 -target arm64-apple-macosx13.0 -module-cache-path "$cache"
       -file-prefix-map "$PWD=." -Osize -whole-module-optimization
       -Xlinker -dead_strip -Xlinker -x)
common=(LensRenderer.swift Oracle.swift Wishes.swift Link.swift Shake.swift LoginItem/LaunchRule.swift)
mkdir "$scratch/ru.lproj"
cp ru.lproj/Localizable.strings "$scratch/ru.lproj/"
swiftc "${flags[@]}" "${common[@]}" AutoLaunch.swift Language.swift Tests/*.swift -o "$scratch/Checks"
"$scratch/Checks"

app="$scratch/Eightball.app"
helper="$app/Contents/Library/LoginItems/EightballLauncher.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources" "$helper/Contents/MacOS"
swiftc "${flags[@]}" LoginItem/*.swift -o "$helper/Contents/MacOS/EightballLauncher"
swiftc "${flags[@]}" "${common[@]}" AutoLaunch.swift Language.swift Desktop.swift -o "$app/Contents/MacOS/Eightball"
plutil -lint Info.plist LoginItem/Info.plist ru.lproj/Localizable.strings
cp LoginItem/Info.plist "$helper/Contents/"
codesign --force --sign - --options runtime "$helper"
cp Info.plist "$app/Contents/"
cp Lens.metal Orb.icns "$resources/"
mv "$scratch/ru.lproj" "$resources/"
codesign --force --sign - --options runtime "$app"
codesign --verify --deep --strict "$app"

archive=Eightball-macOS-arm64.zip
(
    cd "$scratch"
    zip -q -X -r "$archive" Eightball.app
    ditto -x -k "$archive" verify
    codesign --verify --deep --strict verify/Eightball.app
    test -x verify/Eightball.app/Contents/MacOS/Eightball
    test -x verify/Eightball.app/Contents/Library/LoginItems/EightballLauncher.app/Contents/MacOS/EightballLauncher
)
mv "$scratch/$archive" "build/$archive"
echo "Built and verified build/$archive"

if [[ ${1:-} == --install ]]; then
    # Move the verified copy only. Never merge bundles or open the app.
    [[ -d "$apps" ]] || mkdir -m 700 "$apps"
    [[ ! -L "$apps" && -d "$apps" ]]
    mv -n "$scratch/verify/Eightball.app" "$apps/"
    if [[ -e "$scratch/verify/Eightball.app" ]]; then
        echo "Another copy appeared. Nothing was replaced." >&2
        exit 1
    fi
    codesign --verify --deep --strict "$apps/Eightball.app"
    echo "Installed $apps/Eightball.app. Open it once. Open and quit with Codex and Follow Codex are on by default. Right-click to change either setting."
fi
