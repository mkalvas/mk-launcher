#!/bin/bash
set -eu
cd "$(dirname "$0")"
out="$PWD/.build"
app="$out/MK Launcher.app"
mkdir -p "$app/Contents/MacOS"
compile() {
    xcrun swiftc -module-cache-path "$out/cache" -swift-version 5 -O Engine.swift Sources.swift "$@"
}
if [[ ${1:-} == test ]]; then
    compile Tests.swift -o "$out/tests"
    "$out/tests"
    exit
fi
compile Favorites.swift Shortcut.swift Placement.swift Firefox.swift main.swift -o "$app/Contents/MacOS/MKLauncher"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
