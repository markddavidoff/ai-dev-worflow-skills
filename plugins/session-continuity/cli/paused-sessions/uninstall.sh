#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/paused_sessions.py"
LINK="$HOME/.local/bin/paused-sessions"

if [[ -L "$LINK" && "$(readlink "$LINK")" == "$SRC" ]]; then
  rm "$LINK"
  echo "Removed $LINK"
else
  echo "No symlink at $LINK pointing here; nothing to do."
fi
