#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$SCRIPT_DIR/paused_sessions.py"
BIN_DIR="$HOME/.local/bin"
LINK="$BIN_DIR/paused-sessions"

chmod +x "$SRC"
mkdir -p "$BIN_DIR"
ln -sfn "$SRC" "$LINK"
echo "Linked $LINK -> $SRC"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) echo "Warning: $BIN_DIR is not on your \$PATH. Add it to use 'paused-sessions'." >&2 ;;
esac
