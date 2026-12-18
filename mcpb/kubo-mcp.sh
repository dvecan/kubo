#!/bin/sh
# Runs the kubo-mcp that comes with the installed Kubo, so the extension always matches the app
# and runs a program macOS already let open.
for dir in /Applications "$HOME/Applications"; do
    bin="$dir/Kubo.app/Contents/MacOS/kubo-mcp"
    [ -x "$bin" ] && exec "$bin"
done
echo "Kubo is not installed. Download it from https://github.com/dvecan/kubo" >&2
exit 1
