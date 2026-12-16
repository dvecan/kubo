#!/usr/bin/env bash
# Opens Kubo with example data (a throwaway copy, your tasks are not touched).
# Quit the demo from the "…" menu and your Kubo comes back.
set -euo pipefail
APP="${1:-$HOME/Applications/Kubo.app}"
pkill -x Kubo || true
sleep 0.5
open -W -n "$APP" --args --demo
open "$APP"
