#!/usr/bin/env bash
# extract-to-marketplace/scripts/analyze-deps.sh
#
# Dependency-graph analyzer for the extract-to-marketplace skill. Scans a
# selected subset of this monorepo's top-level skill directories for
# references that cross the subset boundary, so a later vendoring step knows
# what it must carry along or flag as an unmet outside reference.
#
# Usage:
#   analyze-deps.sh <repo-root> <skill-dir>...
#
# <repo-root> is the monorepo root. Each <skill-dir> is one top-level skill
# directory being carved into the subset (the set being extracted together).
#
# Output contract: one line per finding, tab-delimited, to stdout:
#   <skill>\t<ref-kind>\t<class>\t<target>
#
#   skill    = basename of the selected skill directory the finding came from
#   ref-kind = skill-ref | shared-lib | script | agent | persona | command |
#              external-dep | symlink
#   class    = inside-subset | outside-subset | outside-repo
#   target   = the resolved absolute path of the reference — except for
#              external-dep, where target is the literal external-deps.toml
#              pattern that matched (an external dependency has no in-repo
#              path by definition)
#
# Classification:
#   inside-subset   target resolves under one of the selected <skill-dir> args
#   outside-subset  target resolves under <repo-root> but outside the set
#   outside-repo    target resolves outside <repo-root> entirely (an escaping
#                   symlink, or any external-deps.toml entry)
#
# This is a report, not a gate: it always exits 0, performs no writes, and is
# safe to call repeatedly (e.g. by a later vendoring step re-scanning a staged
# bundle for unmet outside references). Excludes .git and common build-output
# directories (node_modules, dist, build, .next, target, venv, .venv,
# __pycache__) from every file-tree walk.
#
# Reference detection, per selected skill directory:
#   - skill-ref / shared-lib / script: a content match on another top-level
#     repo directory's name, as a bare word or a leading path segment (e.g.
#     "other-dir" or "other-dir/scripts/x.sh"). Classified skill-ref when
#     that directory owns its own SKILL.md, script when it is the repo's
#     top-level `scripts/` directory, shared-lib otherwise. A skill never
#     reports a reference to itself (zero information).
#   - agent / persona / command: a content match on a path-shaped token
#     ending in `.persona`, or landing in an `agents/` or `commands/`
#     directory and ending in `.md`.
#   - symlink: every symlink found under the skill directory, resolved one
#     hop with readlink (a relative target is resolved against the
#     symlink's own directory, lexically — no filesystem existence check
#     is required to classify it).
#   - external-dep: every `pattern = "..."` value in
#     <repo-root>/external-deps.toml that appears in the skill's files.
#     Always class outside-repo.
#
# Strictly bash-3.2 compatible (no `declare -A` / associative arrays, no
# other bash-4-only construct) — this is an OSS-extraction utility whose
# scripts may ship inside a published plugin and run on stock macOS bash
# 3.2, not just this repo's controlled dev/CI environment. Skill-vs-shared-
# lib membership uses a sentinel-delimited lookup string instead of an
# associative array (see SKILL_ENTRIES below). No jq, no GNU-only flags.

set -uo pipefail

if [ "$#" -lt 2 ]; then
  echo "usage: analyze-deps.sh <repo-root> <skill-dir>..." >&2
  exit 0
fi

REPO_ROOT="$1"; shift

if [ ! -d "$REPO_ROOT" ]; then
  echo "analyze-deps: no such repo root: $REPO_ROOT" >&2
  exit 0
fi
REPO_ABS="$(cd "$REPO_ROOT" && pwd)"

SELECTED_ABS=()
for d in "$@"; do
  [ -d "$d" ] && SELECTED_ABS+=("$(cd "$d" && pwd)")
done

if [ "${#SELECTED_ABS[@]}" -eq 0 ]; then
  echo "analyze-deps: no valid skill directories given" >&2
  exit 0
fi

TAB=$'\t'
OUT="$(mktemp)" || exit 0
trap 'rm -f "$OUT"' EXIT

# Directories pruned from every file-tree walk (by directory, not filename).
FIND_PRUNE=(
  -name .git -o -name node_modules -o -name __pycache__ -o
  -name dist -o -name build -o -name .next -o -name target -o
  -name venv -o -name .venv
)

# Lexically resolve a (possibly relative) path against a base dir. No
# filesystem existence check and no symlink resolution of its own — the
# caller resolves one readlink hop at a time before calling this.
lexical_abspath() {
  local path="$1" base="$2" rest p
  case "$path" in
    /*) rest="$path" ;;
    *) rest="$base/$path" ;;
  esac
  local stack=()
  local save_ifs="$IFS"
  IFS='/'
  set -- $rest
  IFS="$save_ifs"
  for p in "$@"; do
    case "$p" in
      ''|'.') continue ;;
      '..')
        [ "${#stack[@]}" -gt 0 ] && stack=("${stack[@]:0:$((${#stack[@]}-1))}")
        ;;
      *) stack+=("$p") ;;
    esac
  done
  if [ "${#stack[@]}" -eq 0 ]; then
    printf '/'
  else
    printf '/%s' "${stack[@]}"
  fi
}

# Classify a resolved absolute path against the selected set / repo root.
classify_path() {
  local target="$1" sd
  for sd in "${SELECTED_ABS[@]}"; do
    case "$target" in
      "$sd"|"$sd"/*) printf 'inside-subset'; return ;;
    esac
  done
  case "$target" in
    "$REPO_ABS"|"$REPO_ABS"/*) printf 'outside-subset'; return ;;
  esac
  printf 'outside-repo'
}

# Resolve a content-matched reference token against its most likely base.
# Every content-matched ref-kind (skill-ref/shared-lib/script/agent/persona/
# command) passes REPO_ABS as the primary base, because a token that names
# another top-level entry (e.g. "skill-b/agents/x.md") is repo-root-
# relative. A same-skill-relative token (e.g. bare "agents/x.md") doesn't
# exist under REPO_ABS, so it falls through to the referencing file's own
# directory — which is what makes that case resolve correctly too.
resolve_reference() {
  local match="$1" primary_base="$2" file_dir="$3" resolved
  resolved="$(lexical_abspath "$match" "$primary_base")"
  if [ ! -e "$resolved" ]; then
    resolved="$(lexical_abspath "$match" "$file_dir")"
  fi
  printf '%s' "$resolved"
}

# Escape the handful of ERE metacharacters that can plausibly appear in a
# directory name before splicing it into a bash extended regex.
regex_escape() {
  printf '%s' "$1" | sed -e 's/[.[\*^$]/\\&/g'
}

emit() {
  printf '%s%s%s%s%s%s%s\n' "$1" "$TAB" "$2" "$TAB" "$3" "$TAB" "$4" >> "$OUT"
}

# Top-level repo entries (candidate sibling skills / shared dirs), and which
# of them own a SKILL.md at their own root (making them a skill, not a bare
# shared-lib or scripts directory). Membership is a sentinel-delimited
# lookup string (":name1:name2:...") rather than an associative array, so
# this works on bash 3.2 (no `declare -A`) as well as bash 4+. Directory
# names never contain ":", so a ":name:" substring check is unambiguous.
ENTRY_NAMES=()
SKILL_ENTRIES=":"
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  case "$entry" in .*) continue ;; esac
  ENTRY_NAMES+=("$entry")
  if [ -f "$REPO_ABS/$entry/SKILL.md" ]; then
    SKILL_ENTRIES="${SKILL_ENTRIES}${entry}:"
  fi
done < <(find "$REPO_ABS" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; 2>/dev/null)

is_skill_entry() {
  case "$SKILL_ENTRIES" in
    *":$1:"*) return 0 ;;
    *) return 1 ;;
  esac
}

for SELF_ABS in "${SELECTED_ABS[@]}"; do
  SELF_NAME="$(basename "$SELF_ABS")"

  # Every non-pruned file under this skill, visited once and reused for
  # both the content scan below and the external-deps scan further down.
  FILES=()
  while IFS= read -r -d '' file; do
    FILES+=("$file")
  done < <(find "$SELF_ABS" \( -type d \( "${FIND_PRUNE[@]}" \) \) -prune -o -type f -print0 2>/dev/null)

  # ---- content scan: sibling top-level dirs, agents/personas/commands ----
  if [ "${#FILES[@]}" -gt 0 ]; then
    for file in "${FILES[@]}"; do
      file_dir="$(cd "$(dirname "$file")" && pwd)"
      while IFS= read -r line || [ -n "$line" ]; do

        for entry in "${ENTRY_NAMES[@]}"; do
          [ "$entry" = "$SELF_NAME" ] && continue
          esc="$(regex_escape "$entry")"
          re="(^|[^A-Za-z0-9_.-])(${esc}(/[A-Za-z0-9_./-]*)?)([^A-Za-z0-9_-]|\$)"
          if [[ "$line" =~ $re ]]; then
            match="${BASH_REMATCH[2]}"
            resolved="$(resolve_reference "$match" "$REPO_ABS" "$file_dir")"
            class="$(classify_path "$resolved")"
            if is_skill_entry "$entry"; then
              kind=skill-ref
            elif [ "$entry" = "scripts" ]; then
              kind=script
            else
              kind=shared-lib
            fi
            emit "$SELF_NAME" "$kind" "$class" "$resolved"
          fi
        done

        # Primary base is REPO_ABS, not SELF_ABS: a token like
        # "skill-b/agents/x.md" names another skill from this skill's own
        # files and must resolve repo-root-relative, exactly like the
        # skill-ref/shared-lib/script matches above. A bare same-skill token
        # like "agents/x.md" doesn't exist under REPO_ABS, so it falls
        # through to the file's own directory, same as before.
        if [[ "$line" =~ ([A-Za-z0-9_./-]+\.persona) ]]; then
          match="${BASH_REMATCH[1]}"
          resolved="$(resolve_reference "$match" "$REPO_ABS" "$file_dir")"
          emit "$SELF_NAME" persona "$(classify_path "$resolved")" "$resolved"
        fi

        if [[ "$line" =~ ([A-Za-z0-9_./-]*agents/[A-Za-z0-9_.-]+\.md) ]]; then
          match="${BASH_REMATCH[1]}"
          resolved="$(resolve_reference "$match" "$REPO_ABS" "$file_dir")"
          emit "$SELF_NAME" agent "$(classify_path "$resolved")" "$resolved"
        fi

        if [[ "$line" =~ ([A-Za-z0-9_./-]*commands/[A-Za-z0-9_.-]+\.md) ]]; then
          match="${BASH_REMATCH[1]}"
          resolved="$(resolve_reference "$match" "$REPO_ABS" "$file_dir")"
          emit "$SELF_NAME" command "$(classify_path "$resolved")" "$resolved"
        fi

      done < "$file"
    done
  fi

  # ---- structural scan: symlinks ----
  while IFS= read -r -d '' link; do
    link_dir="$(cd "$(dirname "$link")" && pwd)"
    raw_target="$(readlink "$link")"
    [ -n "$raw_target" ] || continue
    resolved="$(lexical_abspath "$raw_target" "$link_dir")"
    emit "$SELF_NAME" symlink "$(classify_path "$resolved")" "$resolved"
  done < <(find "$SELF_ABS" \( -type d \( "${FIND_PRUNE[@]}" \) \) -prune -o -type l -print0 2>/dev/null)

  # ---- external-deps.toml: every catalogued pattern found in this skill's
  # files is, by definition, outside the repo. ----
  MANIFEST="$REPO_ABS/external-deps.toml"
  if [ -f "$MANIFEST" ] && [ "${#FILES[@]}" -gt 0 ]; then
    while IFS= read -r pattern; do
      [ -n "$pattern" ] || continue
      if grep -qF -- "$pattern" "${FILES[@]}" 2>/dev/null; then
        emit "$SELF_NAME" external-dep outside-repo "$pattern"
      fi
    done < <(grep -E '^pattern *= *"' "$MANIFEST" | sed -E 's/^pattern *= *"(.*)"/\1/')
  fi

done

sort -u "$OUT"
exit 0
