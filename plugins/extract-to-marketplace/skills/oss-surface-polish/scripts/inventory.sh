#!/usr/bin/env bash
# oss-surface-polish/scripts/inventory.sh
#
# Stack-agnostic public-surface inventory. Reports which expected
# open-source surface files are present or missing in a repo root. This is
# a report, not a gate: it never edits anything and always exits 0.
#
# Usage:
#   inventory.sh <root>
#
# Expected surface names, each checked case-insensitively and
# extension-insensitively against a top-level file whose basename (minus
# extension) matches the name:
#   README            - README, README.md, readme.rst, ...
#   LICENSE           - LICENSE, LICENSE.txt, license.md, ...
#   CONTRIBUTING      - CONTRIBUTING, CONTRIBUTING.md, ...
#   SECURITY          - SECURITY, SECURITY.md, ...
#   NOTICE            - NOTICE, NOTICE.txt, ...
#   CODE_OF_CONDUCT   - CODE_OF_CONDUCT, CODE_OF_CONDUCT.md, ...
#   ONBOARDING        - satisfied by any of: docs/tutorial*, a top-level
#                        TUTORIAL* file, or a top-level quickstart* file
#                        (all case-insensitive; any extension)
#
# Output contract: one tab-delimited line per name, in the order listed
# above:
#   PRESENT<TAB><name>   or   MISSING<TAB><name>
# Exit status is always 0, including when <root> doesn't exist (reported as
# every name MISSING, with a diagnostic on stderr) — this script reports,
# it does not gate.

set -euo pipefail

ROOT="${1:-.}"

NAMES=(README LICENSE CONTRIBUTING SECURITY NOTICE CODE_OF_CONDUCT ONBOARDING)

if [ ! -d "$ROOT" ]; then
  echo "inventory: no such directory: $ROOT" >&2
  for name in "${NAMES[@]}"; do
    printf 'MISSING\t%s\n' "$name"
  done
  exit 0
fi

# has_top_level_match <basename-without-extension>
# True if $ROOT contains a top-level, non-directory entry whose name
# matches "<basename>" or "<basename>.*", case-insensitively.
has_top_level_match() {
  local base="$1" hit
  hit=$(find "$ROOT" -maxdepth 1 -type f \
             \( -iname "$base" -o -iname "${base}.*" \) -print -quit 2>/dev/null)
  [ -n "$hit" ]
}

# has_onboarding
# True if ONBOARDING is satisfied by docs/tutorial*, a top-level TUTORIAL*
# file, or a top-level quickstart* file (all case-insensitive).
has_onboarding() {
  local hit
  hit=$(find "$ROOT/docs" -maxdepth 1 -type f -iname 'tutorial*' -print -quit 2>/dev/null || true)
  [ -n "$hit" ] && return 0

  hit=$(find "$ROOT" -maxdepth 1 -type f -iname 'tutorial*' -print -quit 2>/dev/null)
  [ -n "$hit" ] && return 0

  hit=$(find "$ROOT" -maxdepth 1 -type f -iname 'quickstart*' -print -quit 2>/dev/null)
  [ -n "$hit" ] && return 0

  return 1
}

report() {
  local name="$1" present="$2"
  if [ "$present" = "1" ]; then
    printf 'PRESENT\t%s\n' "$name"
  else
    printf 'MISSING\t%s\n' "$name"
  fi
}

for name in "${NAMES[@]}"; do
  if [ "$name" = "ONBOARDING" ]; then
    if has_onboarding; then
      report "$name" 1
    else
      report "$name" 0
    fi
  elif has_top_level_match "$name"; then
    report "$name" 1
  else
    report "$name" 0
  fi
done

exit 0
