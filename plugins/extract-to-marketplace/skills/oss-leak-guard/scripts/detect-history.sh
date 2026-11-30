#!/usr/bin/env bash
# oss-leak-guard/scripts/detect-history.sh
#
# Advisory heuristic: recommends the clean-init publish path (drop git
# history, re-commit from a sanitized snapshot) once a repo's history is no
# longer trivial. Detection only — this script never touches history, and
# it is never itself a gate.
#
# Usage:
#   detect-history.sh <root>
#
# Threshold: more than 1 commit reachable from HEAD triggers the
# recommendation. A zero-commit or single-commit repo is "fresh enough to
# publish as-is" and produces no output — as is a directory that isn't a
# git repository at all (an expected input for this script, not an error).
#
# Output: prints exactly the token RECOMMEND_CLEAN_INIT when the threshold
# is exceeded; prints nothing otherwise. Always exits 0.

set -uo pipefail

ROOT="${1:-.}"

COUNT=$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null) || COUNT=0

# Defensive: anything that isn't a plain non-negative integer (should not
# happen given the fallback above, but a guard against a bad outcome is
# cheaper than a crash) is treated as zero.
case "$COUNT" in
  ''|*[!0-9]*) COUNT=0 ;;
esac

if [ "$COUNT" -gt 1 ]; then
  echo "RECOMMEND_CLEAN_INIT"
fi

exit 0
