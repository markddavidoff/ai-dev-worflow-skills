#!/usr/bin/env bash
# oss-leak-guard/scripts/scan-confirmed.sh
#
# Enforcement scanner for an operator-confirmed blocklist. Where
# discover-vocab.sh only ever *suggests* candidate terms, this script
# *enforces* a list the operator has already reviewed and confirmed.
#
# Usage:
#   scan-confirmed.sh <root> [blocklist]
#
# Blocklist resolution, highest precedence first:
#   1. explicit <blocklist> argument
#   2. $OSS_LEAK_GUARD_BLOCKLIST_FILE env var
#   3. default: <root>/.oss-leak-guard.blocklist
#
# Blocklist format: newline-separated entries. Blank lines and lines
# starting with "#" are ignored. Two entry kinds:
#   term:<text>     - literal, case-sensitive match against file CONTENT.
#                      Each matching line emits category DOMAIN_VOCAB.
#   glob:<pattern>  - shell-glob match against each file's PATH, relative
#                      to <root>. Each matching file emits category
#                      WITHHELD_ASSET.
# Any other line shape is reported as malformed and otherwise ignored.
#
# An absent or empty blocklist is NOT a finding: this is the normal state
# for a repo that hasn't run the interactive confirm step yet. It prints a
# one-line skip notice (to stderr) and exits 0, mirroring the "no
# blocklist -> skip" convention used by the private workflow this
# generalizes. The blocklist file itself — gitignored, operator-maintained —
# is where any project-specific terms live at run time; this script never
# embeds any.
#
# Output contract: each finding is one tab-delimited line to stdout:
#   CATEGORY<TAB>path<TAB>line<TAB>detail
# Exit status is non-zero iff at least one finding was emitted. A clean run
# (blocklist present and non-empty, but nothing matches) prints nothing and
# exits 0.
#
# Excludes from traversal: .git, node_modules, __pycache__, *.pyc, and
# common build-output dirs (dist, build, .next, target, venv, .venv) — same
# set as scan-static.sh.
#
# Lineage: generalizes an internal confirmed-domain-vocabulary content
# check and a withheld-asset-class path check into one stack-agnostic
# scanner; no project-specific names retained — only generic logic.

set -uo pipefail

ROOT="${1:-.}"
BLOCKLIST="${2:-${OSS_LEAK_GUARD_BLOCKLIST_FILE:-$ROOT/.oss-leak-guard.blocklist}}"

if [ ! -d "$ROOT" ]; then
  echo "scan-confirmed: no such directory: $ROOT" >&2
  exit 2
fi

if [ ! -s "$BLOCKLIST" ]; then
  echo "scan-confirmed: no blocklist at $BLOCKLIST (or empty) - skipping confirmed-term scan" >&2
  exit 0
fi

FOUND=0

# Directory names pruned entirely from traversal (by directory, not by
# incidental filename match — see the -type d guard in the find below).
FIND_PRUNE=(
  -name .git -o -name node_modules -o -name __pycache__ -o
  -name dist -o -name build -o -name .next -o -name target -o
  -name venv -o -name .venv
)

emit() {
  # emit CATEGORY path line detail
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4"
  FOUND=1
}

TMP_FILES=$(mktemp) || exit 2
trap 'rm -f "$TMP_FILES" "$TMP_FILES.tmp"' EXIT

find "$ROOT" \( -type d \( "${FIND_PRUNE[@]}" \) \) -prune -o \
     -type f ! -name '*.pyc' -print > "$TMP_FILES"

# The blocklist itself commonly lives inside <root> (the default path).
# Never scan it against its own entries — an entry's own "term:" or "glob:"
# prefix line would otherwise self-match (e.g. "term:Atlas" contains
# "Atlas") and falsely report a finding on every run.
if [ -f "$BLOCKLIST" ]; then
  grep -vFx -- "$BLOCKLIST" "$TMP_FILES" > "$TMP_FILES.tmp" || true
  mv "$TMP_FILES.tmp" "$TMP_FILES"
fi

# --- term:<text> -> DOMAIN_VOCAB, matched against file content -------------
scan_term() {
  local term="$1" file line_no content clean
  [ -n "$term" ] || return 0
  while IFS= read -r file; do
    while IFS=: read -r line_no content; do
      [ -n "$line_no" ] || continue
      clean=$(printf '%s' "$content" | tr '\t' ' ')
      emit "DOMAIN_VOCAB" "$file" "$line_no" "$clean"
    done < <(grep -nIF -- "$term" "$file" 2>/dev/null || true)
  done < "$TMP_FILES"
}

# --- glob:<pattern> -> WITHHELD_ASSET, matched against each file's path,
# relative to ROOT ----------------------------------------------------------
scan_glob() {
  local pattern="$1" file rel
  [ -n "$pattern" ] || return 0
  while IFS= read -r file; do
    rel="${file#"$ROOT"/}"
    case "$rel" in
      $pattern)
        emit "WITHHELD_ASSET" "$file" "0" "matches withheld-asset glob: $pattern"
        ;;
    esac
  done < "$TMP_FILES"
}

while IFS= read -r entry || [ -n "$entry" ]; do
  entry="${entry%$'\r'}"   # tolerate CRLF-terminated blocklist files
  [ -n "$entry" ] || continue
  case "$entry" in
    \#*) continue ;;
    term:*) scan_term "${entry#term:}" ;;
    glob:*) scan_glob "${entry#glob:}" ;;
    *) echo "scan-confirmed: ignoring malformed blocklist entry: $entry" >&2 ;;
  esac
done < "$BLOCKLIST"

[ "$FOUND" -eq 0 ] && exit 0
exit 1
