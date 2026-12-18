#!/bin/zsh
# Build the signed bundle first. With --build-only, leave it in .build.
set -eu
cd "$(dirname "$0")"

case "$*" in
    "")           destination=/Applications ;;
    --build-only) destination="$PWD/.build" ;;
    *) echo "Usage: $0 [--build-only]" >&2; exit 2 ;;
esac

swift build -c release
products=$(swift build -c release --show-bin-path)
staging=$(mktemp -d "$destination/.stanza.XXXXXX")
app="$staging/Stanza.app"
installed="$destination/Stanza.app"
resources="$app/Contents/Resources"
iconset="$staging/AppIcon.iconset"

cleanup() {
    # Never discard the previous installation if moving the new one failed.
    if [[ -d "$staging/previous.app" ]]; then
        if [[ -e "$installed" ]] || ! mv "$staging/previous.app" "$installed"; then
            echo "Previous app saved in $staging/previous.app" >&2
            return
        fi
    fi
    rm -rf "$staging"
}
trap cleanup EXIT

mkdir -p "$app/Contents/MacOS" "$resources" "$iconset"
cp "$products/StandingDeskTimer" "$app/Contents/MacOS/"
cp -R "$products/StandingDeskTimer_StandingDeskTimer.bundle" "$resources/"
cp Scripts/Info.plist "$app/Contents/"

for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Sources/StandingDeskTimer/icon.png \
        --out "$iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" Sources/StandingDeskTimer/icon.png \
        --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$resources/AppIcon.icns"
codesign --deep --force --sign - "$app"
codesign --verify --deep --strict "$app"

bundle_id=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
is_stanza_bundle() {
    [[ -d "$1" && "$(plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null)" == "$bundle_id" ]]
}

if [[ -e "$installed" ]]; then
    if ! is_stanza_bundle "$installed"; then
        echo "Cannot verify the bundle ID of $installed. Leaving it in place." >&2
        exit 1
    fi
    mv "$installed" "$staging/previous.app"
fi
mv "$app" "$installed"
rm -rf "$staging/previous.app"
echo "Built $installed"

if [[ "$destination" == /Applications ]]; then
    # Migrate installations that predate the Stanza rename.
    legacy="$destination/StandingDeskTimer.app"
    if is_stanza_bundle "$legacy"; then rm -rf "$legacy"; fi
    # Otherwise open can foreground the previous build.
    if pkill -x StandingDeskTimer; then sleep 1; fi
    open "$installed"
fi
