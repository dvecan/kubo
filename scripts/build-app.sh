#!/usr/bin/env bash
# Builds Kubo.app into ./build.
#   scripts/build-app.sh            release build, plus build/Kubo.mcpb for Claude Desktop
#   scripts/build-app.sh --install  also copies the app to ~/Applications
#   CONFIG=debug scripts/build-app.sh
#   scripts/demo.sh                 opens the installed app with example data
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-release}"
APP="build/Kubo.app"

swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

# assets/AppIcon.icon is an Icon Composer icon with glass, shine and shadow off, so macOS 26 shows the logo flat.
# actool also writes AppIcon.icns for older macOS. It needs Xcode, not just the command line tools.
if [[ ! -f build/icon/Assets.car || -n "$(find assets/AppIcon.icon -newer build/icon/Assets.car)" ]]; then
    rm -rf build/icon && mkdir -p build/icon
    xcrun actool "$PWD/assets/AppIcon.icon" --compile "$PWD/build/icon" --app-icon AppIcon --platform macosx \
        --minimum-deployment-target 14.0 --output-partial-info-plist "$PWD/build/icon/partial.plist" > /dev/null
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Kubo" "$APP/Contents/MacOS/Kubo"
cp "$BIN_DIR/kubo-mcp" "$APP/Contents/MacOS/kubo-mcp"  # the MCP server for Claude
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/icon/AppIcon.icns build/icon/Assets.car "$APP/Contents/Resources/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

# Kubo.mcpb: adds Kubo's MCP server to Claude Desktop with one click. A copy goes in the app, for
# "Instalar en Claude" in the "…" menu, and build/Kubo.mcpb is for the release.
sips -s format png -Z 512 build/icon/AppIcon.icns --out build/icon/AppIcon.png > /dev/null
python3 mcpb/build.py "$APP/Contents/MacOS/kubo-mcp" Resources/Info.plist build/icon/AppIcon.png build/Kubo.mcpb
cp build/Kubo.mcpb "$APP/Contents/Resources/"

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
