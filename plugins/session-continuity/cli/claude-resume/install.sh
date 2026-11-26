#!/usr/bin/env bash
# Install ~/.local/bin/claude-resume as a symlink pointing at the script in
# this repo. Idempotent.
#
# Source dir is derived from this script's location, so the repo can be moved
# without breaking the symlink (re-run after moving).
#
# Reverse with ./uninstall.sh.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
BIN_DIR="$HOME/.local/bin"
NAME="claude-resume"
SRC="$SCRIPT_DIR/$NAME"
DST="$BIN_DIR/$NAME"

if [[ ! -x "$SRC" ]]; then
  echo "error: $SRC missing or not executable" >&2
  exit 1
fi

mkdir -p "$BIN_DIR"

if [[ -L "$DST" ]]; then
  target=$(readlink "$DST")
  if [[ "$target" == "$SRC" ]]; then
    echo "ok:   $NAME → $SRC (already linked)"
  else
    echo "fix:  $NAME was linked elsewhere ($target); replacing"
    rm "$DST"
    ln -s "$SRC" "$DST"
    echo "link: $NAME → $SRC"
  fi
elif [[ -e "$DST" ]]; then
  echo "error: $DST exists and is not a symlink; refusing to overwrite." >&2
  echo "       Move it aside and re-run, e.g.: mv '$DST' '$DST.bak'" >&2
  exit 1
else
  ln -s "$SRC" "$DST"
  echo "link: $NAME → $SRC"
fi

# Warn if ~/.local/bin isn't on PATH so the command actually resolves.
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    echo
    echo "warning: $BIN_DIR is not on your \$PATH."
    echo "         Add this to your shell profile (~/.zshrc):"
    echo "           export PATH=\"\$HOME/.local/bin:\$PATH\""
    ;;
esac

echo
echo "Done. Verify: which claude-resume (expect $DST)"
echo "(open a new shell or run 'hash -r' to pick up the new resolution)"
