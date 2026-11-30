#!/usr/bin/env bats
# extract-to-marketplace/tests/propose-groups.bats
#
# TDD tests for propose-groups.sh, the plugin-group proposal step. Every
# fixture is a hand-written graph file in analyze-deps.sh's own output
# format (<skill>\t<ref-kind>\t<class>\t<target>), built fresh under
# $BATS_TEST_TMPDIR with neutral placeholder skill names (skill-a, skill-b,
# skill-c) — nothing here scans this repo or depends on analyze-deps.sh.
#
# Output contract under test: one line per (group, skill) membership,
# tab-delimited, to stdout: GROUP\t<group-id>\t<skill>. Group ids are
# deterministic: group-1, group-2, ... assigned by each group's
# lexicographically-smallest member, independent of input line order.
# Always exits 0.

PROPOSE="$BATS_TEST_DIRNAME/../scripts/propose-groups.sh"
TAB=$'\t'

has_line() {
  # $1 = the exact expected line (already tab-joined)
  printf '%s\n' "$output" | grep -F -q -x -- "$1"
}

line_count() {
  printf '%s\n' "$output" | grep -c . || true
}

@test "two skills that reference each other land in one group" {
  # Review-Focus mutual reference: skill-a's graph line names skill-b as a
  # skill-ref target, and skill-b's line names skill-a right back. Built
  # under a throwaway repo dir purely so the target strings look like real
  # resolved paths; the script never touches the filesystem at those paths.
  repo="$BATS_TEST_TMPDIR/repo-mutual"
  mkdir -p "$repo/skill-a" "$repo/skill-b"
  graph="$BATS_TEST_TMPDIR/graph-mutual.tsv"
  printf '%s\n' \
    "skill-a${TAB}skill-ref${TAB}inside-subset${TAB}${repo}/skill-b" \
    "skill-b${TAB}skill-ref${TAB}inside-subset${TAB}${repo}/skill-a" \
    > "$graph"

  # Termination proof: this `run` call blocks until propose-groups.sh
  # exits. If the clustering looped forever on this A<->B mutual
  # reference, this test would hang the whole suite rather than fail
  # cleanly — reaching the assertions below IS the termination evidence.
  run "$PROPOSE" "$graph"

  [ "$status" -eq 0 ]
  has_line "GROUP${TAB}group-1${TAB}skill-a"
  has_line "GROUP${TAB}group-1${TAB}skill-b"
  [ "$(line_count)" -eq 2 ]
}

@test "two unrelated skills with no shared deps land in separate groups" {
  graph="$BATS_TEST_TMPDIR/graph-unrelated.tsv"
  printf '%s\n' \
    "skill-a${TAB}shared-lib${TAB}outside-subset${TAB}${BATS_TEST_TMPDIR}/lib-x/util.sh" \
    "skill-b${TAB}shared-lib${TAB}outside-subset${TAB}${BATS_TEST_TMPDIR}/lib-y/util.sh" \
    > "$graph"

  run "$PROPOSE" "$graph"

  [ "$status" -eq 0 ]
  has_line "GROUP${TAB}group-1${TAB}skill-a"
  has_line "GROUP${TAB}group-2${TAB}skill-b"
  [ "$(line_count)" -eq 2 ]
}

@test "three skills sharing one vendored lib land in one group" {
  # Lines deliberately out of alphabetical skill order (c, a, b) to prove
  # the resulting group id / membership doesn't depend on input order.
  lib="$BATS_TEST_TMPDIR/shared-lib/util.sh"
  graph="$BATS_TEST_TMPDIR/graph-shared.tsv"
  printf '%s\n' \
    "skill-c${TAB}shared-lib${TAB}outside-subset${TAB}${lib}" \
    "skill-a${TAB}shared-lib${TAB}outside-subset${TAB}${lib}" \
    "skill-b${TAB}shared-lib${TAB}outside-subset${TAB}${lib}" \
    > "$graph"

  run "$PROPOSE" "$graph"

  [ "$status" -eq 0 ]
  has_line "GROUP${TAB}group-1${TAB}skill-a"
  has_line "GROUP${TAB}group-1${TAB}skill-b"
  has_line "GROUP${TAB}group-1${TAB}skill-c"
  [ "$(line_count)" -eq 3 ]
}

@test "always exits 0, even with no arguments or a missing graph file" {
  run "$PROPOSE"
  [ "$status" -eq 0 ]

  run "$PROPOSE" "$BATS_TEST_TMPDIR/does-not-exist.tsv"
  [ "$status" -eq 0 ]
}
