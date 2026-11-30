#!/usr/bin/env bash
# extract-to-marketplace/scripts/vendor.sh
#
# Vendoring step for the extract-to-marketplace skill. Copies operator-
# approved out-of-subset dependencies into a staging bundle so a plugin
# carved from this monorepo installs and runs standalone, and flags any
# unapproved outside dependency that remains.
#
# Usage:
#   vendor.sh <repo-root> <staging-dir> <approved-list-file>
#
# Precondition: <staging-dir> already holds a direct copy of the selected
# skill directories, one top-level directory per skill, using the same
# names as the corresponding <repo-root>/<name> directories — including any
# symlink inside them preserved verbatim. That's the shape a plain `cp -r`
# of the subset produces before vendoring runs; building that initial copy
# is a separate, earlier step and out of scope here. vendor.sh infers the
# subset from <staging-dir>'s top-level directory names and re-derives each
# one's real on-disk dependencies by scanning its <repo-root> counterpart
# with analyze-deps.sh (never from the staged copy itself, whose lexical
# resolution can't tell "not vendored yet" from "doesn't exist").
#
# approved-list-file format: one approved dependency target per line,
# matching the <target> field analyze-deps.sh emits (an absolute path for
# every ref-kind except external-dep, where target is the literal
# external-deps.toml pattern string). Blank lines and lines starting with
# `#` are ignored. The file must exist — a missing approved-list-file is a
# usage error, never silently treated as "approve nothing" or "approve
# everything".
#
# Output contract, one line per finding to stdout, tab-delimited:
#   VENDORED\t<target>\t<dest>   an approved dependency now has a real,
#                                 non-symlink copy at <dest> inside the bundle
#   UNMET\t<target>              an outside dependency is still referenced
#                                 and was not approved — never vendored
#
# A single target can produce more than one VENDORED line: once for the
# dependency's own top-level copy alongside the staged skills (so a content
# reference like "shared-lib/util.sh" keeps resolving), and once more for
# every symlink inside a staged skill that pointed at it (so that symlink
# itself stops being a symlink, per the Review-Focus requirement below).
#
# Exit code: non-zero if an approved dependency's source can't be found on
# disk, or if any UNMET line is emitted. Exit 0 only when every outside
# dependency referenced by the subset is approved and now has a real,
# in-bundle copy — a fully self-contained bundle.
#
# Why this reuses analyze-deps.sh instead of re-implementing reference
# scanning: it is invoked exactly once, against <repo-root> and the
# subset's *original* directories (never the staged copy — see the
# precondition note above), to build the one dependency graph this script
# both vendors from and derives UNMET from. A second pass re-scanning the
# staged bundle was considered and rejected: analyze-deps.sh's content-
# reference resolution falls back to a skill-relative guess whenever its
# first guess doesn't exist on disk, which silently misclassifies an
# un-vendored (not-yet-existing) dependency as something else entirely when
# the "repo root" being scanned is the half-built staging dir itself. The
# one-pass-against-the-original design sidesteps that failure mode.
#
# Symlink rewriting (the Review-Focus case: a symlinked shared lib, the
# normal cross-skill-reference shape in this monorepo) can't reuse
# analyze-deps.sh's graph for the *mapping* step, because the graph records
# a symlink's resolved target but not the symlink's own path — so there's
# nothing in the graph to say which staged file to replace. That mapping
# (find each symlink under the staged skill directories, re-resolve it
# against its real <repo-root> counterpart) is a few lines of `readlink`
# and `cd`, not a re-implementation of analyze-deps.sh's regex-based
# content/structural scanner or its classifier.
#
# Strictly bash-3.2 compatible (no `declare -A` / associative arrays) —
# matches analyze-deps.sh's own portability requirement, since this script
# may ship inside a published plugin and run on stock macOS bash 3.2.

set -uo pipefail

usage() {
  echo "usage: vendor.sh <repo-root> <staging-dir> <approved-list-file>" >&2
}

if [ "$#" -ne 3 ]; then
  usage
  exit 1
fi

REPO_ROOT="$1"
STAGING_DIR="$2"
APPROVED_LIST_FILE="$3"

if [ ! -d "$REPO_ROOT" ]; then
  echo "vendor: no such repo root: $REPO_ROOT" >&2
  exit 1
fi
if [ ! -d "$STAGING_DIR" ]; then
  echo "vendor: no such staging dir: $STAGING_DIR" >&2
  exit 1
fi
if [ ! -f "$APPROVED_LIST_FILE" ]; then
  echo "vendor: no such approved-list file: $APPROVED_LIST_FILE" >&2
  exit 1
fi

REPO_ABS="$(cd "$REPO_ROOT" && pwd)"
STAGING_ABS="$(cd "$STAGING_DIR" && pwd)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ANALYZE_DEPS="$SCRIPT_DIR/analyze-deps.sh"
if [ ! -f "$ANALYZE_DEPS" ]; then
  echo "vendor: analyze-deps.sh not found next to vendor.sh: $ANALYZE_DEPS" >&2
  exit 1
fi

TAB=$'\t'

APPROVED_TMP="$(mktemp)" || exit 1
UNMET_TMP="$(mktemp)" || exit 1
trap 'rm -f "$APPROVED_TMP" "$UNMET_TMP"' EXIT

# ---- load the approved-list-file ----
while IFS= read -r line || [ -n "$line" ]; do
  trimmed="$(printf '%s' "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
  [ -n "$trimmed" ] || continue
  case "$trimmed" in
    '#'*) continue ;;
  esac
  printf '%s\n' "$trimmed" >> "$APPROVED_TMP"
done < "$APPROVED_LIST_FILE"

is_approved() {
  grep -qxF -- "$1" "$APPROVED_TMP"
}

add_unmet() {
  printf '%s\n' "$1" >> "$UNMET_TMP"
}

# A target under <repo-root> vendors by its first path segment, so a
# content reference into a sibling directory (e.g. "shared-lib/util.sh")
# still resolves once that whole directory lands beside the staged skills.
# A target entirely outside <repo-root> has no such segment; vendor it by
# its own basename instead.
top_level_name() {
  local target="$1" rel
  case "$target" in
    "$REPO_ABS"/*)
      rel="${target#$REPO_ABS/}"
      printf '%s' "${rel%%/*}"
      ;;
    *)
      basename "$target"
      ;;
  esac
}

# Where a specific target lands inside the staging bundle: the same
# relative suffix under <repo-root>, replayed under <staging-dir>.
compute_dest() {
  local target="$1"
  case "$target" in
    "$REPO_ABS"/*)
      printf '%s%s' "$STAGING_ABS" "${target#$REPO_ABS}"
      ;;
    *)
      printf '%s/%s' "$STAGING_ABS" "$(basename "$target")"
      ;;
  esac
}

MISSING=0

# ---- subset: infer from <staging-dir>'s own top-level directories ----
SUBSET_NAMES=()
while IFS= read -r n; do
  [ -n "$n" ] || continue
  case "$n" in .*) continue ;; esac
  SUBSET_NAMES+=("$n")
done < <(find "$STAGING_ABS" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; 2>/dev/null)

ORIGINAL_SKILL_ABS=()
if [ "${#SUBSET_NAMES[@]}" -gt 0 ]; then
  for n in "${SUBSET_NAMES[@]}"; do
    [ -d "$REPO_ABS/$n" ] && ORIGINAL_SKILL_ABS+=("$REPO_ABS/$n")
  done
fi

# ---- build the one dependency graph this script works from ----
GRAPH=""
if [ "${#ORIGINAL_SKILL_ABS[@]}" -gt 0 ]; then
  GRAPH="$(bash "$ANALYZE_DEPS" "$REPO_ABS" "${ORIGINAL_SKILL_ABS[@]}")"
fi

# Unique (kind, target) pairs for every finding that crosses the subset
# boundary — inside-subset findings need no vendoring.
UNIQUE_DEPS=""
if [ -n "$GRAPH" ]; then
  UNIQUE_DEPS="$(printf '%s\n' "$GRAPH" | awk -F'\t' '$3 != "inside-subset" { print $2 "\t" $4 }' | sort -u)"
fi

# ---- vendor each approved dependency; collect UNMET for the rest ----
while IFS=$'\t' read -r kind target; do
  [ -n "$kind" ] || continue

  if [ "$kind" = "external-dep" ]; then
    # No file to copy for an external dependency — only its approval
    # status matters.
    is_approved "$target" || add_unmet "$target"
    continue
  fi

  if ! is_approved "$target"; then
    add_unmet "$target"
    continue
  fi

  if [ ! -e "$target" ]; then
    echo "vendor: approved dependency not found on disk: $target" >&2
    MISSING=1
    continue
  fi

  topname="$(top_level_name "$target")"
  case "$target" in
    "$REPO_ABS"/*) top_source="$REPO_ABS/$topname" ;;
    *) top_source="$target" ;;
  esac
  top_dest="$STAGING_ABS/$topname"

  if [ ! -e "$top_dest" ]; then
    if ! cp -RL "$top_source" "$top_dest" 2>/dev/null; then
      echo "vendor: failed to copy $top_source to $top_dest" >&2
      MISSING=1
      continue
    fi
  fi

  dest="$(compute_dest "$target")"
  if [ -e "$dest" ]; then
    printf 'VENDORED%s%s%s%s\n' "$TAB" "$target" "$TAB" "$dest"
  else
    echo "vendor: approved dependency not found after copy: $target" >&2
    MISSING=1
  fi
done <<< "$UNIQUE_DEPS"

# ---- rewrite every staged symlink that points at an approved dependency
# into a real, non-symlink copy in place (Review-Focus: a symlinked shared
# lib, the normal cross-skill-reference shape in this monorepo, must never
# ship as a dangling symlink). Re-resolved against the *original* repo
# location, one readlink hop, because the staged copy's own symlink target
# is meaningless until the dependency it points at actually exists there. ----
if [ "${#SUBSET_NAMES[@]}" -gt 0 ]; then
  for name in "${SUBSET_NAMES[@]}"; do
    skill_staging="$STAGING_ABS/$name"
    [ -d "$skill_staging" ] || continue

    while IFS= read -r -d '' sl; do
      rel="${sl#$STAGING_ABS/}"
      orig="$REPO_ABS/$rel"
      [ -L "$orig" ] || continue

      raw="$(readlink "$orig")"
      [ -n "$raw" ] || continue

      case "$raw" in
        /*)
          real_source="$raw"
          ;;
        *)
          tdir="$(cd "$(dirname "$orig")" 2>/dev/null && pwd)" || continue
          rdir="$(cd "$tdir" && cd "$(dirname "$raw")" 2>/dev/null && pwd)" || continue
          real_source="$rdir/$(basename "$raw")"
          ;;
      esac

      [ -e "$real_source" ] || continue

      if is_approved "$real_source"; then
        rm -f "$sl"
        cp -RL "$real_source" "$sl"
        printf 'VENDORED%s%s%s%s\n' "$TAB" "$real_source" "$TAB" "$sl"
      fi
    done < <(find "$skill_staging" -type l -print0 2>/dev/null)
  done
fi

# ---- emit UNMET, deduplicated ----
HAVE_UNMET=0
if [ -s "$UNMET_TMP" ]; then
  HAVE_UNMET=1
  sort -u "$UNMET_TMP" | while IFS= read -r t; do
    printf 'UNMET%s%s\n' "$TAB" "$t"
  done
fi

if [ "$MISSING" -eq 1 ] || [ "$HAVE_UNMET" -eq 1 ]; then
  exit 1
fi
exit 0
