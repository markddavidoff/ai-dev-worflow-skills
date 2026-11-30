#!/usr/bin/env bash
# extract-to-marketplace/scripts/propose-groups.sh
#
# Plugin-group proposal step for the extract-to-marketplace skill. Consumes
# the dependency graph produced by analyze-deps.sh and clusters the
# selected skills (graph column 1) into candidate plugin groups, so one
# extraction run can carve multiple cohesive plugins out of the monorepo
# instead of always producing one plugin per skill.
#
# Usage:
#   propose-groups.sh <graph-file>
#
# <graph-file> holds analyze-deps.sh's own output verbatim: tab-delimited
# lines `<skill>\t<ref-kind>\t<class>\t<target>`, ref-kind in
# skill-ref|shared-lib|script|agent|persona|command|external-dep|symlink,
# class in inside-subset|outside-subset|outside-repo (see analyze-deps.sh's
# header for the full contract). This script reads ONLY the graph file —
# it never re-scans the repo and never consults vendor.sh's approved-list-
# file, so it runs before, or independent of, any vendoring/approval
# decision (CONTROLLER RULING: grouping is a property of the graph alone,
# not of which outside dependency later gets vendor-approved).
#
# Node set: the distinct <skill> values in column 1 — exactly the skills
# the graph was built from (analyze-deps.sh's selected subset).
#
# Edge-derivation rules:
#   (i)  skill-ref edge: skill A has a skill-ref line whose <target> names
#        another skill B that is in the node set — B appears as an exact
#        path segment of <target> (matched with a leading "/" or as the
#        whole string, never a bare substring, so "skill-a" never matches
#        "skill-ab"). The edge is undirected: a one-directional reference
#        from A to B still merges A and B into the same group.
#   (ii) shared-dependency edge: skills A and B each have a line whose
#        ref-kind is one of shared-lib|script|agent|persona|command|
#        symlink|external-dep AND whose class is outside-subset or
#        outside-repo, referencing the exact same <target> string.
#        skill-ref lines are excluded from this rule on purpose — they're
#        covered by rule (i), which checks node-set membership of the
#        target rather than raw string equality between two lines.
#
# Clustering: union-find (disjoint-set) over the node set, using each
# node's position in NODE_LIST (sorted, deduplicated) as its index.
# PARENT[i] starts as i; union(a, b) points find(a)'s root at find(b)'s
# root, a no-op when they're already the same root. This can't loop on a
# mutual or longer cyclic reference (A -> B and B -> A, or A -> B -> C ->
# A): the first union that connects two nodes already makes find() return
# the same root for both of them, so every later union touching that pair
# is a same-root no-op rather than a new parent pointer — union-find's
# parent pointers only ever point from a node toward its current root, so
# no walk from a node to its root can re-enter a node already on that
# walk. No recursion and no separate "visited" set are needed for this
# guarantee.
#
# Determinism: NODE_LIST is sorted before indices are assigned, so the
# union-find structure itself never depends on the graph's line order.
# Group ids are assigned deterministically on top of that: for each final
# disjoint set, its "key" is the lexicographically smallest skill name in
# it; sets are sorted by that key, and group-1, group-2, ... are assigned
# in that sorted order. Member skills within a group are also emitted
# sorted. The same input graph, in any line order, always produces the
# same GROUP output.
#
# Output contract: one line per (group, skill) membership, tab-delimited,
# to stdout:
#   GROUP\t<group-id>\t<skill>
# group-id is "group-<n>", 1-based, assigned per the determinism rule
# above. Always exits 0 — this is a proposal, not a gate. A missing,
# empty, or malformed graph-file argument yields no output, not an error
# exit.
#
# Strictly bash-3.2 compatible (no `declare -A` / associative arrays, no
# other bash-4-only construct) — matches analyze-deps.sh's and vendor.sh's
# own portability requirement, since this script may ship inside a
# published plugin and run on stock macOS bash 3.2. The "which skills
# reference this target" lookup below uses the same sentinel-delimited-
# string trick as analyze-deps.sh's SKILL_ENTRIES, not an associative
# array. No jq, no GNU-only flags.

set -uo pipefail

GRAPH_FILE="${1:-}"

if [ -z "$GRAPH_FILE" ]; then
  echo "usage: propose-groups.sh <graph-file>" >&2
  exit 0
fi
if [ ! -f "$GRAPH_FILE" ]; then
  echo "propose-groups: no such graph file: $GRAPH_FILE" >&2
  exit 0
fi

TAB=$'\t'

# ---- node set: distinct column-1 skill names, sorted ----
NODE_LIST=()
while IFS= read -r name; do
  [ -n "$name" ] || continue
  NODE_LIST+=("$name")
done < <(cut -f1 "$GRAPH_FILE" 2>/dev/null | sort -u)

NODE_COUNT="${#NODE_LIST[@]}"
if [ "$NODE_COUNT" -eq 0 ]; then
  exit 0
fi

# Index of a skill name in NODE_LIST, or -1 if absent.
node_index() {
  local name="$1" i=0
  while [ "$i" -lt "$NODE_COUNT" ]; do
    if [ "${NODE_LIST[$i]}" = "$name" ]; then
      printf '%d' "$i"
      return 0
    fi
    i=$((i + 1))
  done
  printf '%d' -1
}

# ---- union-find over NODE_LIST indices ----
PARENT=()
i=0
while [ "$i" -lt "$NODE_COUNT" ]; do
  PARENT[$i]=$i
  i=$((i + 1))
done

uf_find() {
  local x="$1"
  while [ "${PARENT[$x]}" != "$x" ]; do
    x="${PARENT[$x]}"
  done
  printf '%d' "$x"
}

uf_union() {
  local a="$1" b="$2" ra rb
  ra="$(uf_find "$a")"
  rb="$(uf_find "$b")"
  [ "$ra" = "$rb" ] && return 0
  PARENT[$ra]=$rb
}

# True if <target> ($1) names skill <name> ($2) as an exact path segment
# (leading "/" or the whole string) — never a bare substring, so
# "skill-a" never matches "skill-ab".
target_names_skill() {
  local target="$1" name="$2"
  case "$target" in
    "$name"|*"/$name"|*"/$name/"*) return 0 ;;
  esac
  return 1
}

# ---- rule (i): skill-ref edges ----
while IFS="$TAB" read -r skill kind class target || [ -n "$skill" ]; do
  [ -n "$skill" ] || continue
  [ "$kind" = "skill-ref" ] || continue

  a_idx="$(node_index "$skill")"
  [ "$a_idx" -ge 0 ] || continue

  j=0
  while [ "$j" -lt "$NODE_COUNT" ]; do
    other="${NODE_LIST[$j]}"
    if [ "$other" != "$skill" ] && target_names_skill "$target" "$other"; then
      uf_union "$a_idx" "$j"
    fi
    j=$((j + 1))
  done
done < "$GRAPH_FILE"

# ---- rule (ii): shared-dependency edges ----
# TARGET_LIST[k] / TARGET_SKILLS[k] are parallel arrays. TARGET_SKILLS[k]
# is a sentinel-delimited ":skillA:skillB:..." string of every distinct
# skill seen referencing TARGET_LIST[k] so far — a bash-3.2-safe stand-in
# for a target -> skill-set map (same pattern as analyze-deps.sh's
# SKILL_ENTRIES).
TARGET_LIST=()
TARGET_SKILLS=()
TARGET_COUNT=0

find_target_slot() {
  local t="$1" k=0
  while [ "$k" -lt "$TARGET_COUNT" ]; do
    if [ "${TARGET_LIST[$k]}" = "$t" ]; then
      printf '%d' "$k"
      return 0
    fi
    k=$((k + 1))
  done
  printf '%d' -1
}

while IFS="$TAB" read -r skill kind class target || [ -n "$skill" ]; do
  [ -n "$skill" ] || continue
  case "$kind" in
    shared-lib|script|agent|persona|command|symlink|external-dep) ;;
    *) continue ;;
  esac
  case "$class" in
    outside-subset|outside-repo) ;;
    *) continue ;;
  esac

  slot="$(find_target_slot "$target")"
  if [ "$slot" -lt 0 ]; then
    slot=$TARGET_COUNT
    TARGET_LIST[$slot]="$target"
    TARGET_SKILLS[$slot]=":"
    TARGET_COUNT=$((TARGET_COUNT + 1))
  fi

  case "${TARGET_SKILLS[$slot]}" in
    *":$skill:"*) ;;
    *) TARGET_SKILLS[$slot]="${TARGET_SKILLS[$slot]}${skill}:" ;;
  esac
done < "$GRAPH_FILE"

k=0
while [ "$k" -lt "$TARGET_COUNT" ]; do
  members="${TARGET_SKILLS[$k]}"
  MEMBER_ARR=()
  rest="${members#:}"
  while [ -n "$rest" ]; do
    MEMBER_ARR+=("${rest%%:*}")
    rest="${rest#*:}"
  done
  if [ "${#MEMBER_ARR[@]}" -ge 2 ]; then
    first_idx="$(node_index "${MEMBER_ARR[0]}")"
    m=1
    while [ "$m" -lt "${#MEMBER_ARR[@]}" ]; do
      other_idx="$(node_index "${MEMBER_ARR[$m]}")"
      [ "$other_idx" -ge 0 ] && uf_union "$first_idx" "$other_idx"
      m=$((m + 1))
    done
  fi
  k=$((k + 1))
done

# ---- collect final groups: root index -> sentinel-delimited member list ----
ROOT_LIST=()
ROOT_MEMBERS=()
ROOT_COUNT=0

find_root_slot() {
  local r="$1" k=0
  while [ "$k" -lt "$ROOT_COUNT" ]; do
    if [ "${ROOT_LIST[$k]}" = "$r" ]; then
      printf '%d' "$k"
      return 0
    fi
    k=$((k + 1))
  done
  printf '%d' -1
}

i=0
while [ "$i" -lt "$NODE_COUNT" ]; do
  root="$(uf_find "$i")"
  slot="$(find_root_slot "$root")"
  if [ "$slot" -lt 0 ]; then
    slot=$ROOT_COUNT
    ROOT_LIST[$slot]="$root"
    ROOT_MEMBERS[$slot]=""
    ROOT_COUNT=$((ROOT_COUNT + 1))
  fi
  ROOT_MEMBERS[$slot]="${ROOT_MEMBERS[$slot]}${NODE_LIST[$i]}"$'\n'
  i=$((i + 1))
done

# ---- determinism: key each group by its smallest member, sort groups by
# that key, assign group-1, group-2, ... in that order; sort members
# within each group too. ----
GROUP_KEYS=()
GROUP_SORTED_MEMBERS=()
g=0
while [ "$g" -lt "$ROOT_COUNT" ]; do
  sorted_members="$(printf '%s' "${ROOT_MEMBERS[$g]}" | sort)"
  key="$(printf '%s\n' "$sorted_members" | head -n1)"
  GROUP_KEYS[$g]="$key"
  GROUP_SORTED_MEMBERS[$g]="$sorted_members"
  g=$((g + 1))
done

ORDER="$(g=0
  while [ "$g" -lt "$ROOT_COUNT" ]; do
    printf '%s\t%d\n' "${GROUP_KEYS[$g]}" "$g"
    g=$((g + 1))
  done | sort -k1,1)"

group_num=1
while IFS="$TAB" read -r key idx; do
  [ -n "$idx" ] || continue
  printf '%s\n' "${GROUP_SORTED_MEMBERS[$idx]}" | while IFS= read -r member; do
    [ -n "$member" ] || continue
    printf 'GROUP%s%s%s%s\n' "$TAB" "group-$group_num" "$TAB" "$member"
  done
  group_num=$((group_num + 1))
done <<< "$ORDER"

exit 0
