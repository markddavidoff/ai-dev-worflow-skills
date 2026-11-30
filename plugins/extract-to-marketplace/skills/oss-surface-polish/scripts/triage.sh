#!/usr/bin/env bash
# oss-surface-polish/scripts/triage.sh
#
# Checks PRESENT public-surface files for common quality gaps, per the
# heuristics in oss-surface-polish/triage-checklist.md. Self-contained: it
# re-detects which surface files are present on its own — same
# case/extension-insensitive matching idea as inventory.sh — rather than
# shelling out to inventory.sh. It never relies on inventory.sh's exit
# status for anything: inventory.sh always exits 0, even on a bad root, so
# it can never signal a triage result.
#
# Usage:
#   triage.sh <root>
#
# Checked names: README, CONTRIBUTING, SECURITY. LICENSE, NOTICE,
# CODE_OF_CONDUCT, and ONBOARDING have no automated heuristics yet (see
# triage-checklist.md for why) and are not checked.
#
# Output contract: each failed heuristic is one tab-delimited line to
# stdout:
#   TRIAGE<TAB>name<TAB>gap
# Exit status is non-zero iff at least one gap was emitted. A clean run
# (every PRESENT checked file passes every heuristic, or none of the
# checked names are present) prints nothing and exits 0. A non-existent
# root is treated the same as "nothing present": silent, exit 0 — this
# script reports gaps, it does not gate on a bad invocation.

set -euo pipefail

ROOT="${1:-.}"

if [ ! -d "$ROOT" ]; then
  exit 0
fi

FOUND=0
MIN_LINES=5

emit() {
  # emit name gap
  printf 'TRIAGE\t%s\t%s\n' "$1" "$2"
  FOUND=1
}

# find_surface_file <basename-without-extension>
# Prints the path of a top-level, non-directory entry in $ROOT whose name
# matches "<basename>" or "<basename>.*", case-insensitively (mirrors
# inventory.sh's has_top_level_match). Prints nothing if absent.
find_surface_file() {
  local base="$1"
  find "$ROOT" -maxdepth 1 -type f \
       \( -iname "$base" -o -iname "${base}.*" \) -print -quit 2>/dev/null
}

# substantive_line_count <file>
# Number of non-blank (ignoring pure-whitespace) lines in <file>.
substantive_line_count() {
  grep -c -v -E '^[[:space:]]*$' "$1" 2>/dev/null || true
}

check_readme() {
  local file="$1" lines
  lines=$(substantive_line_count "$file")
  if [ "$lines" -lt "$MIN_LINES" ]; then
    emit "README" "too thin ($lines substantive line(s)) — reads as a stub, not a real README"
  fi
  if ! grep -qiE '^#{1,6}[[:space:]]*(quick ?start|getting started)' "$file" 2>/dev/null; then
    emit "README" "missing a Quickstart/Getting Started heading"
  fi
}

check_contributing() {
  local file="$1" lines
  lines=$(substantive_line_count "$file")
  if [ "$lines" -lt "$MIN_LINES" ]; then
    emit "CONTRIBUTING" "too thin ($lines substantive line(s)) — reads as a stub"
  fi
}

check_security() {
  local file="$1" lines
  lines=$(substantive_line_count "$file")
  if [ "$lines" -lt "$MIN_LINES" ]; then
    emit "SECURITY" "too thin ($lines substantive line(s)) — reads as a stub"
  fi
  if ! grep -qiE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}|mailto:|security advisor|report(ing)? a vulnerability' "$file" 2>/dev/null; then
    emit "SECURITY" "missing a disclosure contact (an email address or a reporting link)"
  fi
}

file=$(find_surface_file "README")
[ -n "$file" ] && check_readme "$file"

file=$(find_surface_file "CONTRIBUTING")
[ -n "$file" ] && check_contributing "$file"

file=$(find_surface_file "SECURITY")
[ -n "$file" ] && check_security "$file"

[ "$FOUND" -eq 0 ] && exit 0
exit 1
