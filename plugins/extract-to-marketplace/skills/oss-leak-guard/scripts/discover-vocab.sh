#!/usr/bin/env bash
# oss-leak-guard/scripts/discover-vocab.sh
#
# Advisory domain-vocabulary discovery heuristic. Surfaces candidate
# domain-specific terms — capitalized or identifier-shaped tokens (contain
# an uppercase letter, a digit, or an underscore) that occur frequently
# under <root> but are absent from the generic baseline wordlist. Plain
# lowercase-alphabetic tokens are never candidates: they read as ordinary
# prose, not a codename or identifier, no matter how rare.
#
# This feeds a later interactive operator-confirm step. It does not decide
# anything itself.
#
# Usage:
#   discover-vocab.sh [root]        (root defaults to ".")
#
# Output contract: one candidate per line to stdout, ranked high-to-low:
#   SCORE<TAB>TERM
# Score = frequency count in <root>, weighted x2 for tokens that start with
# an uppercase letter (proper-noun/codename shaped) and x1 otherwise
# (lowercase-led identifiers such as snake_case names or var2). This is a
# ranking heuristic for an operator to confirm, not a precision filter.
#
# RULING: this scanner is advisory, not a gate. It ALWAYS exits 0 — with
# candidates, with none, or on a bad root — and is deliberately exempt from
# the "non-zero iff findings" contract the other scanners in this skill
# follow. Deliberately does not use `set -e`: grep returning "no match" is
# the normal, expected case throughout this script and must never abort it.
#
# Excludes from traversal: .git, node_modules, __pycache__, *.pyc, and
# common build-output dirs (dist, build, .next, target, venv, .venv) — same
# set as scan-static.sh.
#
# Lineage: generalizes the discovery half of an internal confirmed-term
# blocklist workflow into a standalone heuristic; no project-specific names
# retained — only generic logic.

set -uo pipefail

ROOT="${1:-.}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BASELINE_FILE="$SCRIPT_DIR/../data/baseline-words.txt"
TAB=$'\t'

# Directory names pruned entirely from traversal (by directory, not by
# incidental filename match — see the -type d guard in the find below).
FIND_PRUNE=(
  -name .git -o -name node_modules -o -name __pycache__ -o
  -name dist -o -name build -o -name .next -o -name target -o
  -name venv -o -name .venv
)

finish() {
  # Advisory heuristic: always exit 0, no matter what happened above.
  exit 0
}

if [ ! -d "$ROOT" ]; then
  echo "discover-vocab: no such directory: $ROOT" >&2
  finish
fi

TMP_TOKENS=$(mktemp) || finish
TMP_COUNTS=$(mktemp) || finish
TMP_BASELINE=$(mktemp) || finish
trap 'rm -f "$TMP_TOKENS" "$TMP_COUNTS" "$TMP_BASELINE"' EXIT

# Normalize + sort the baseline once for fast exact-line lookups. A missing
# baseline file degrades to "nothing is baseline" rather than erroring.
if [ -f "$BASELINE_FILE" ]; then
  tr 'A-Z' 'a-z' < "$BASELINE_FILE" | sort -u > "$TMP_BASELINE"
else
  : > "$TMP_BASELINE"
fi

# --- collect every identifier-like token (letter-led, length >= 3) from
# every non-pruned file under ROOT, one token per line, case preserved ----
: > "$TMP_TOKENS"
while IFS= read -r -d '' file; do
  grep -ohIE '[A-Za-z][A-Za-z0-9_]{2,}' "$file" 2>/dev/null >> "$TMP_TOKENS"
done < <(find "$ROOT" \( -type d \( "${FIND_PRUNE[@]}" \) \) -prune -o \
               -type f ! -name '*.pyc' -print0 2>/dev/null)

# --- frequency count, case-sensitive (so "Zorblax" and any stray lowercase
# variant are counted separately; lowercase variants get filtered next) ---
sort "$TMP_TOKENS" | uniq -c > "$TMP_COUNTS"

TMP_RESULTS=$(mktemp) || finish
trap 'rm -f "$TMP_TOKENS" "$TMP_COUNTS" "$TMP_BASELINE" "$TMP_RESULTS"' EXIT

while read -r count token; do
  [ -n "${token:-}" ] || continue

  # Qualifier: plain lowercase-alphabetic tokens are ordinary prose, never
  # a candidate — regardless of baseline membership.
  if [[ "$token" =~ ^[a-z]+$ ]]; then
    continue
  fi

  lc_token=$(printf '%s' "$token" | tr 'A-Z' 'a-z')

  # Absent from baseline (case-insensitive exact-line match)?
  if grep -Fxq -- "$lc_token" "$TMP_BASELINE"; then
    continue
  fi

  weight=1
  if [[ "$token" =~ ^[A-Z] ]]; then
    weight=2
  fi
  score=$((count * weight))

  printf '%s\t%s\n' "$score" "$token" >> "$TMP_RESULTS"
done < "$TMP_COUNTS"

if [ -s "$TMP_RESULTS" ]; then
  sort -t "$TAB" -k1,1nr -k2,2 "$TMP_RESULTS"
fi

finish
