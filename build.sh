#!/bin/bash
set -euo pipefail
case "${1:-build}" in
    build|test|install) ;;
    *) echo "Usage: $0 [build|test|install]" >&2; exit 2 ;;
esac
cd "$(dirname "$0")"
out="$PWD/.build"
app="$out/MK Launcher.app"
mkdir -p "$out"
compile() {
    xcrun swiftc -module-cache-path "$out/cache" -swift-version 5 -O Engine.swift Sources.swift "$@"
}
if [[ ${1:-} == test ]]; then
    compile Tests.swift -o "$out/tests"
    "$out/tests"
    exit
fi
mkdir -p "$app/Contents/MacOS"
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

[[ ${1:-} == install ]] || exit 0

dest="$HOME/Applications/MK Launcher.app"
mkdir -p "$HOME/Applications"
if [[ -L "$dest" ]] || { [[ -e "$dest" ]] &&
    [[ $(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist") != dev.mkalvas.mk-launcher ]]; }; then
    echo "Refusing to replace unexpected app at $dest" >&2
    exit 1
fi

# Stage on the destination volume before interrupting the running launcher.
stage=$(mktemp -d "$HOME/Applications/.mk-install.XXXXXX")
previous="$stage/previous.app"
trap 'if [[ -e "$previous" ]]; then echo "Previous build saved at $previous" >&2; else rm -rf -- "$stage"; fi' EXIT
ditto "$app" "$stage/new.app"
codesign --verify --strict "$stage/new.app"

launcher_pids() {
    ps -ww -U "$(id -u)" -o pid=,comm= | awk -v exe="$1/Contents/MacOS/MKLauncher" '
        { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0 == exe) print pid }
    '
}

# Only stop this checkout's build and the per-user installation.
for bundle in "$app" "$dest"; do
    for pid in $(launcher_pids "$bundle"); do
        kill -TERM "$pid"
        for ((i=0; i<50; i++)); do
            kill -0 "$pid" 2>/dev/null || break
            sleep 0.1
        done
        if kill -0 "$pid" 2>/dev/null; then
            echo "MK Launcher did not quit. Installation stopped." >&2
            exit 1
        fi
    done
done

if [[ -e "$dest" ]]; then
    mv "$dest" "$previous"
fi
if mv "$stage/new.app" "$dest" && open "$dest"; then
    sleep 1
    if [[ -n $(launcher_pids "$dest") ]]; then
        rm -rf -- "$previous"
        echo "Installed and running: $dest"
        exit 0
    fi
fi

echo "MK Launcher failed to start." >&2
if [[ -e "$dest" ]]; then mv "$dest" "$stage/failed.app"; fi
if [[ -e "$previous" ]]; then
    mv "$previous" "$dest"
    open "$dest"
    echo "Restored previous build." >&2
fi
exit 1
