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
icons="$out/AppIcon.iconset"
mkdir -p "$icons" "$app/Contents/Resources"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" AppIcon.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" AppIcon.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"
