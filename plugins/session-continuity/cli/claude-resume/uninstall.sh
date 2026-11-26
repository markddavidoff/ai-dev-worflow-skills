#!/usr/bin/env bash
# Remove ~/.local/bin/claude-resume IF it is a symlink pointing at this repo.
# Leaves real files or symlinks pointing elsewhere untouched.
#
# Reverse with ./install.sh.

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
BIN_DIR="$HOME/.local/bin"
NAME="claude-resume"
SRC="$SCRIPT_DIR/$NAME"
DST="$BIN_DIR/$NAME"

if [[ -L "$DST" ]]; then
  target=$(readlink "$DST")
  if [[ "$target" == "$SRC" ]]; then
    rm "$DST"
    echo "unlink: $NAME"
  else
    echo "skip:   $NAME (symlink not ours: → $target)"
  fi
elif [[ -e "$DST" ]]; then
  echo "skip:   $NAME (real file, not a symlink — leaving in place)"
else
  echo "skip:   $NAME (not present)"
fi

echo
echo "Done. (open a new shell or run 'hash -r' to pick up the change)"
