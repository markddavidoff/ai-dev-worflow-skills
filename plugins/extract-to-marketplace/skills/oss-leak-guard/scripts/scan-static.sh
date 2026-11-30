#!/usr/bin/env bash
# oss-leak-guard/scripts/scan-static.sh
#
# Deterministic, stack-agnostic static scanner for pre-publish path/reference
# hygiene. Text/pattern based only — no language-toolchain dependency — so it
# runs the same way over any repo. Detect-and-suggest only: this script never
# edits a scanned file.
#
# Usage:
#   scan-static.sh [root]        (root defaults to ".")
#
# Categories:
#   ABS_PATH      - a /Users/, /home/, /root/, ~/, Windows user path
#                    (C:\Users\...), or UNC path (\\host\share) (not /usr,
#                    /etc, /bin — those don't match the pattern at all, so
#                    they're never flagged)
#   TRACKER_REF   - an "issue #NN" or "ABC-123"-shaped tracker reference,
#                    except when the hyphenated token is a known standard
#                    id (UTF-8, SHA-256, an SPDX license id like GPL-3.0 or
#                    Apache-2.0, ...) — see TRACKER_ALLOWLIST below
#   INTERNAL_URL  - a URL whose host looks private (corp/internal/intranet/vpn/lan)
#   SYMLINK       - a symlink whose target is absolute, or textually points
#                    into a "work/tooling" checkout
#
# Output contract: each finding is one tab-delimited line to stdout:
#   CATEGORY<TAB>path<TAB>line<TAB>detail
# Exit status is non-zero iff at least one finding was emitted. A clean run
# prints nothing and exits 0.
#
# Excludes from traversal: .git, node_modules, __pycache__, *.pyc, common
# build-output dirs (dist, build, .next, target, venv, .venv), and this
# script's own tests/ dir (synthetic leak-pattern fixtures that exist to
# exercise the detectors below, not real findings).
#
# Lineage: generalized from an internal pre-publish path-hygiene script; no
# project-specific names retained — only generic patterns, no codenames.

set -euo pipefail

ROOT="${1:-.}"

if [ ! -d "$ROOT" ]; then
  echo "scan-static: no such directory: $ROOT" >&2
  exit 2
fi

# Resolve to absolute so traversal paths always compare cleanly against
# SELF_TESTS_DIR below (also absolute) regardless of how ROOT was passed in.
ROOT="$(cd "$ROOT" && pwd)"

FOUND=0

# --- generic, stack-agnostic patterns (no project-specific vocabulary) -----
# ABS_PATH also covers /root/, Windows user paths (C:\Users\...), and UNC
# paths (\\host\share). Deliberately conservative: bare /usr, /etc, /bin
# never match any alternative here.
ABS_PATH_RE='(/Users/|/home/|~/|/root/|[A-Za-z]:[\]Users[\]|[\][\][A-Za-z0-9_.$-]+[\])'
TRACKER_REF_RE='(issue #[0-9]+|[A-Z]{2,}-[0-9]+)'
INTERNAL_URL_RE='https?://([A-Za-z0-9_-]+\.)*(internal|corp|intranet|vpn|lan)([./:]|$)'

# TRACKER_REF standard-token allowlist: hyphenated ids that are *shaped*
# like a tracker reference ([A-Z]{2,}-[0-9]+) but are actually a standard
# token — a unit prefix (UTF-8, SHA-256, AES-128, MD-5), a standards-body
# id (ISO-8601, RFC-2119, IEEE-802, ANSI-X9, ECMA-262, PEP-8, UTC-5), or an
# SPDX license id (GPL-3.0, LGPL-2.1, AGPL-3.0, BSD-3-Clause, MIT-0,
# MPL-2.0, EPL-2.0, CC-BY-4.0, Apache-2.0). Matched case-insensitively
# against the token's leading segment (up to its first hyphen).
TRACKER_ALLOWLIST_RE='^(UTF|SHA|AES|MD|ISO|RFC|IEEE|ANSI|GPL|LGPL|AGPL|BSD|MIT|MPL|EPL|CC|APACHE|ECMA|PEP|UTC)$'

# Directory names pruned entirely from traversal (by directory, not by
# incidental filename match — see the -type d guard in each find below).
FIND_PRUNE=(
  -name .git -o -name node_modules -o -name __pycache__ -o
  -name dist -o -name build -o -name .next -o -name target -o
  -name venv -o -name .venv
)

# This scanner's own tests/ dir, pruned by exact path (not by bare "tests"
# name, which would blind the scan to every other skill's tests/ too). Self-
# referential: resolves to wherever this script physically runs from, so it
# still applies when this skill is vendored/copied elsewhere.
SELF_SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SELF_TESTS_DIR="$SELF_SKILL_DIR/tests"

emit() {
  # emit CATEGORY path line detail
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4"
  FOUND=1
}

# is_real_tracker_ref <line-content>
# A line already matched TRACKER_REF_RE. Decide whether it's a *real*
# tracker reference, as opposed to a standard token (UTF-8, GPL-3.0, ...)
# that merely has the same [A-Z]{2,}-[0-9]+ shape. "issue #NN" always
# counts. For hyphenated tokens, walk every hyphenated word on the line
# (e.g. "BSD-3-Clause", "CC-BY-4.0") and check the segment before its
# FIRST hyphen against TRACKER_ALLOWLIST_RE — not just the regex's own
# (possibly mid-token) match, so "CC-BY-4.0" is judged by "CC", not "BY-4".
# Returns 0 (true) iff at least one such token is NOT allowlisted.
is_real_tracker_ref() {
  local content="$1" token prefix
  if printf '%s' "$content" | grep -qE 'issue #[0-9]+'; then
    return 0
  fi
  while IFS= read -r token; do
    [ -n "$token" ] || continue
    printf '%s' "$token" | grep -qE '[A-Z]{2,}-[0-9]+' || continue
    prefix=$(printf '%s' "${token%%-*}" | tr '[:lower:]' '[:upper:]')
    printf '%s' "$prefix" | grep -qE "$TRACKER_ALLOWLIST_RE" || return 0
  done < <(printf '%s' "$content" | grep -oE '[A-Za-z][A-Za-z0-9]*(-[A-Za-z0-9]+)+')
  return 1
}

# --- ABS_PATH / TRACKER_REF / INTERNAL_URL: scan ordinary file content -----
scan_text_patterns() {
  local file line_no content clean
  while IFS= read -r -d '' file; do
    while IFS=: read -r line_no content; do
      [ -n "$line_no" ] || continue
      clean=$(printf '%s' "$content" | tr '\t' ' ')
      emit "ABS_PATH" "$file" "$line_no" "$clean"
    done < <(grep -nIE "$ABS_PATH_RE" "$file" 2>/dev/null || true)

    while IFS=: read -r line_no content; do
      [ -n "$line_no" ] || continue
      is_real_tracker_ref "$content" || continue
      clean=$(printf '%s' "$content" | tr '\t' ' ')
      emit "TRACKER_REF" "$file" "$line_no" "$clean"
    done < <(grep -nIE "$TRACKER_REF_RE" "$file" 2>/dev/null || true)

    while IFS=: read -r line_no content; do
      [ -n "$line_no" ] || continue
      clean=$(printf '%s' "$content" | tr '\t' ' ')
      emit "INTERNAL_URL" "$file" "$line_no" "$clean"
    done < <(grep -nIE "$INTERNAL_URL_RE" "$file" 2>/dev/null || true)
  done < <(find "$ROOT" \( -type d \( "${FIND_PRUNE[@]}" -o -path "$SELF_TESTS_DIR" \) \) -prune -o \
                 -type f ! -name '*.pyc' -print0 2>/dev/null)
}

# --- SYMLINK: flag absolute targets, or targets naming a tooling checkout --
scan_symlinks() {
  local link target reason
  while IFS= read -r -d '' link; do
    target=$(readlink "$link" 2>/dev/null || true)
    [ -n "$target" ] || continue
    reason=""
    case "$target" in
      /*) reason="absolute symlink target" ;;
    esac
    case "$target" in
      *work/tooling*)
        if [ -n "$reason" ]; then
          reason="$reason; points into a tooling checkout"
        else
          reason="points into a tooling checkout"
        fi
        ;;
    esac
    if [ -n "$reason" ]; then
      emit "SYMLINK" "$link" "0" "$reason -> $target"
    fi
  done < <(find "$ROOT" \( -type d \( "${FIND_PRUNE[@]}" -o -path "$SELF_TESTS_DIR" \) \) -prune -o \
                 -type l -print0 2>/dev/null)
}

scan_text_patterns
scan_symlinks

[ "$FOUND" -eq 0 ] && exit 0
exit 1
