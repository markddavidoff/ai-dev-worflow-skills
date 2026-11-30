#!/usr/bin/env bash
# oss-leak-guard/scripts/gate.sh
#
# Fail-closed aggregation gate: runs scan-static.sh and scan-confirmed.sh
# over a tree, merges their tab-delimited findings, and prints one
# human-readable report grouped by category. The scanners own detection and
# the raw tab-delimited output contract; this script owns the report and
# the pass/fail decision — it never scans anything itself.
#
# Usage:
#   gate.sh <root> [blocklist]
#
# <root> is required. [blocklist], when given, is forwarded to
# scan-confirmed.sh via the OSS_LEAK_GUARD_BLOCKLIST_FILE env var — the same
# name scan-confirmed.sh itself resolves against (see that script's header
# for the full precedence chain). gate.sh does not invent a second,
# gate-specific variable, and does not pass a positional blocklist arg
# through — it forwards by setting the one env var scan-confirmed.sh
# already understands, so scan-confirmed.sh's own resolution logic stays
# the single source of truth. When [blocklist] is omitted, any
# OSS_LEAK_GUARD_BLOCKLIST_FILE already set in the calling environment is
# left untouched and flows through as-is.
#
# Exit status:
#   0  - no findings from either scanner ("no leaks")
#   1  - at least one finding from either scanner (fail-closed)
#   2  - operational error: bad root, or a scanner exited unexpectedly
#        (anything other than its own "clean" or "findings" status)
#
# A clean run prints exactly "no leaks" and exits 0. Any findings are
# deduplicated, sorted, and grouped by CATEGORY into a report on stdout,
# and the script exits non-zero — a report that fails to print, or a
# scanner that errors instead of running, must never be mistaken for a
# clean result.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCAN_STATIC="$SCRIPT_DIR/scan-static.sh"
SCAN_CONFIRMED="$SCRIPT_DIR/scan-confirmed.sh"

ROOT="${1:-}"
BLOCKLIST="${2:-}"

if [ -z "$ROOT" ] || [ ! -d "$ROOT" ]; then
  echo "gate: no such directory: ${ROOT:-<missing>}" >&2
  exit 2
fi

if [ -n "$BLOCKLIST" ]; then
  export OSS_LEAK_GUARD_BLOCKLIST_FILE="$BLOCKLIST"
fi

# run_scanner <script> <root>
# Sets globals SCANNER_OUT (stdout) / SCANNER_STATUS (exit code) rather than
# returning via `local` + `$()`, so a scanner's "findings present" exit
# code (1) is observed directly instead of being lost to a subshell.
run_scanner() {
  local script="$1" root="$2"
  SCANNER_OUT=$("$script" "$root")
  SCANNER_STATUS=$?
}

ALL_FINDINGS=""

collect() {
  local script="$1" label="$2"
  run_scanner "$script" "$ROOT"
  case "$SCANNER_STATUS" in
    0) ;; # clean: nothing to add
    1) ALL_FINDINGS="${ALL_FINDINGS}${SCANNER_OUT}"$'\n' ;;
    *)
      echo "gate: $label exited with unexpected status $SCANNER_STATUS" >&2
      exit 2
      ;;
  esac
}

collect "$SCAN_STATIC" "scan-static.sh"
collect "$SCAN_CONFIRMED" "scan-confirmed.sh"

# Drop any blank lines introduced by the joins above, then dedup + sort for
# a deterministic report regardless of which scanner found what first.
FINDINGS=$(printf '%s' "$ALL_FINDINGS" | grep -v '^$' | sort -u || true)

if [ -z "$FINDINGS" ]; then
  echo "no leaks"
  exit 0
fi

echo "oss-leak-guard: leaks found"
echo ""

CATEGORIES=$(printf '%s\n' "$FINDINGS" | cut -f1 | sort -u)
TOTAL=0
while IFS= read -r category; do
  [ -n "$category" ] || continue
  echo "[$category]"
  while IFS=$'\t' read -r cat path line detail; do
    [ "$cat" = "$category" ] || continue
    echo "  $path:$line: $detail"
    TOTAL=$((TOTAL + 1))
  done <<< "$FINDINGS"
  echo ""
done <<< "$CATEGORIES"

CATEGORY_COUNT=$(printf '%s\n' "$CATEGORIES" | grep -c .)
echo "$TOTAL finding(s) across $CATEGORY_COUNT categor(y/ies)."
exit 1
