#!/bin/zsh
# Build and run StandingDeskTimer as a macOS menu bar app
# Uses Swift Package Manager (no Xcode project needed)

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

echo "Building StandingDeskTimer..."
swift build -c release 2>&1

BINARY=".build/release/StandingDeskTimer"

if [ ! -f "$BINARY" ]; then
    echo "Build failed — binary not found at $BINARY"
    exit 1
fi

echo "Build complete."

# Create minimal .app bundle so macOS treats it as an app
APP_DIR="/Applications/Stanza.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"

# Remove the old-named bundle if this is a first-run post-rename
rm -rf "/Applications/StandingDeskTimer.app"
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

# Copy binary
cp "$BINARY" "$MACOS_DIR/StandingDeskTimer"

# Copy resource bundle if present (must live directly under Contents/, not Contents/Resources/,
# so Bundle.main-based lookup in NotificationManager finds it at:
#   <app>/Contents/StandingDeskTimer_StandingDeskTimer.bundle
RESOURCE_BUNDLE=".build/release/StandingDeskTimer_StandingDeskTimer.bundle"
if [ -d "$RESOURCE_BUNDLE" ]; then
    cp -r "$RESOURCE_BUNDLE" "$APP_DIR/Contents/"
fi

# Generate .icns from icon.png
ICON_SRC="Sources/StandingDeskTimer/icon.png"
if [ -f "$ICON_SRC" ]; then
    ICONSET_DIR=$(mktemp -d)/AppIcon.iconset
    mkdir -p "$ICONSET_DIR"
    for SIZE in 16 32 64 128 256 512 1024; do
        sips -z $SIZE $SIZE "$ICON_SRC" --out "$ICONSET_DIR/icon_${SIZE}x${SIZE}.png" >/dev/null 2>&1
    done
    cp "$ICONSET_DIR/icon_32x32.png" "$ICONSET_DIR/icon_16x16@2x.png"
    cp "$ICONSET_DIR/icon_64x64.png" "$ICONSET_DIR/icon_32x32@2x.png"
    cp "$ICONSET_DIR/icon_256x256.png" "$ICONSET_DIR/icon_128x128@2x.png"
    cp "$ICONSET_DIR/icon_512x512.png" "$ICONSET_DIR/icon_256x256@2x.png"
    cp "$ICONSET_DIR/icon_1024x1024.png" "$ICONSET_DIR/icon_512x512@2x.png"
    rm -f "$ICONSET_DIR/icon_64x64.png" "$ICONSET_DIR/icon_1024x1024.png"
    iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns" 2>/dev/null && echo "App icon set." || echo "Icon generation skipped."
    rm -rf "$(dirname "$ICONSET_DIR")"
fi

# Write Info.plist (LSUIElement hides from Dock)
cat > "$APP_DIR/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.oguzooral.StandingDeskTimer</string>
    <key>CFBundleName</key>
    <string>Stanza</string>
    <key>CFBundleDisplayName</key>
    <string>Stanza</string>
    <key>CFBundleExecutable</key>
    <string>StandingDeskTimer</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSUserNotificationAlertStyle</key>
    <string>alert</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
</dict>
</plist>
PLIST

# Ad-hoc code sign
codesign --deep --force --sign - "$APP_DIR" 2>/dev/null && echo "Code signed (ad-hoc)." || echo "Code signing skipped."

# Kill any running instance so `open` actually launches the freshly built
# binary — `open` on its own just foregrounds an existing process, which
# silently masks code changes when the old instance is still running
# (e.g. auto-launched at login via SMAppService).
pkill -x StandingDeskTimer 2>/dev/null && echo "Killed running instance." || true
# Give launchd a moment to notice the process exited before we relaunch.
sleep 1

echo "Launching $APP_DIR..."
open "$APP_DIR"
