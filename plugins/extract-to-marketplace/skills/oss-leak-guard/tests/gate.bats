#!/usr/bin/env bats
# oss-leak-guard/tests/gate.bats
#
# TDD tests for gate.sh (the fail-closed aggregation gate over scan-static.sh
# and scan-confirmed.sh) and detect-history.sh (the clean-init recommendation
# heuristic). Every fixture is built fresh under $BATS_TEST_TMPDIR — nothing
# here ever scans or touches this repo, and every git repo used for history
# detection is a tmp repo created by the test itself.

GATE="$BATS_TEST_DIRNAME/../scripts/gate.sh"
DETECT_HISTORY="$BATS_TEST_DIRNAME/../scripts/detect-history.sh"
TAB=$'\t'

# A tiny local identity so `git commit` works the same in any environment,
# regardless of the host's global git config.
git_commit() {
  local repo="$1" msg="$2"
  git -C "$repo" -c user.email="test@example.com" -c user.name="Test" \
    commit --allow-empty -q -m "$msg"
}

@test "gate fails closed when a scanner finds a leak" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'see /Users/mark/x for details\n' > "$fixture/notes.txt"

  run "$GATE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q -- "$fixture/notes.txt"
  printf '%s\n' "$output" | grep -F -q -- "ABS_PATH"
}

@test "gate passes on a clean fixture" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'just some ordinary text\nnothing sensitive to see here\n' > "$fixture/notes.txt"

  run "$GATE" "$fixture"

  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -F -q -- "no leaks"
}

@test "gate reports findings from both scanners, grouped by category" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'see /Users/mark/x for details\n' > "$fixture/notes.txt"
  printf 'term:Atlas\n' > "$fixture/.oss-leak-guard.blocklist"
  printf 'the Atlas rollout is scheduled\n' > "$fixture/other.txt"

  run "$GATE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q -- "ABS_PATH"
  printf '%s\n' "$output" | grep -F -q -- "DOMAIN_VOCAB"
  printf '%s\n' "$output" | grep -F -q -- "$fixture/notes.txt"
  printf '%s\n' "$output" | grep -F -q -- "$fixture/other.txt"
}

@test "gate exits non-zero on a non-existent root" {
  run "$GATE" "$BATS_TEST_TMPDIR/does-not-exist"

  [ "$status" -ne 0 ]
}

@test "detect-history recommends on a multi-commit repo" {
  repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo"
  git -C "$repo" init -q
  git_commit "$repo" "commit 1"
  git_commit "$repo" "commit 2"
  git_commit "$repo" "commit 3"

  run "$DETECT_HISTORY" "$repo"

  [ "$status" -eq 0 ]
  [ "$output" = "RECOMMEND_CLEAN_INIT" ]
}

@test "detect-history is silent and exit-0 on a zero-commit repo" {
  repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo"
  git -C "$repo" init -q

  run "$DETECT_HISTORY" "$repo"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "detect-history is silent and exit-0 on a single-commit repo" {
  repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo"
  git -C "$repo" init -q
  git_commit "$repo" "only commit"

  run "$DETECT_HISTORY" "$repo"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "detect-history is silent and exit-0 on a non-git directory" {
  plain="$BATS_TEST_TMPDIR/plain"
  mkdir -p "$plain"
  printf 'just a file, no git here\n' > "$plain/notes.txt"

  run "$DETECT_HISTORY" "$plain"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
