#!/usr/bin/env bash
# Builds Kubo.app into ./build.
#   scripts/build-app.sh            release build
#   scripts/build-app.sh --install  also copies the app to ~/Applications
#   CONFIG=debug scripts/build-app.sh
#   scripts/demo.sh                 opens the installed app with example data
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-release}"
APP="build/Kubo.app"

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

if [[ ! -f build/AppIcon.icns || assets/logo.svg -nt build/AppIcon.icns ]]; then
    mkdir -p build
    rm -rf build/AppIcon.iconset
    swift scripts/make-icon.swift build/AppIcon.iconset
    iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Kubo" "$APP/Contents/MacOS/Kubo"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

# Ad-hoc signature: enough to run locally, ask for notifications and use the microphone.
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    DEST="$HOME/Applications/Kubo.app"
    mkdir -p "$HOME/Applications"
    pkill -x Kubo 2>/dev/null || true
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    rm -rf "$APP"  # one Kubo only: Spotlight and Launchpad would list the build copy too
    echo "Installed in ~/Applications"
    open "$DEST"
fi
