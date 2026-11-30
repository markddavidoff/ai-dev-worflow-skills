#!/usr/bin/env bats
# oss-surface-polish/tests/inventory.bats
#
# TDD tests for inventory.sh, the public-surface inventory report. Every
# fixture is built fresh under $BATS_TEST_TMPDIR (a bats-core-managed
# per-test tmp dir) — nothing here ever scans this repo.
#
# Output contract under test: one line per expected surface name, as
#   PRESENT<TAB><name>   or   MISSING<TAB><name>
# for exactly: README, LICENSE, CONTRIBUTING, SECURITY, NOTICE,
# CODE_OF_CONDUCT, ONBOARDING. Detection is case- and extension-insensitive.
# ONBOARDING is satisfied by docs/tutorial*, TUTORIAL*, or quickstart*
# (case-insensitive). This is a report, not a gate: exit status is always 0.

INVENTORY="$BATS_TEST_DIRNAME/../scripts/inventory.sh"
TAB=$'\t'

NAMES=(README LICENSE CONTRIBUTING SECURITY NOTICE CODE_OF_CONDUCT ONBOARDING)

assert_status_for() {
  local name="$1" status="$2"
  local needle="${status}${TAB}${name}"
  printf '%s\n' "$output" | grep -F -q -x -- "$needle"
}

@test "reports MISSING for an empty repo" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  for name in "${NAMES[@]}"; do
    assert_status_for "$name" "MISSING"
  done
}

@test "reports PRESENT for files that exist" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf '# hello\n' > "$fixture/README.md"
  printf 'MIT\n' > "$fixture/LICENSE"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  assert_status_for "README" "PRESENT"
  assert_status_for "LICENSE" "PRESENT"
  assert_status_for "CONTRIBUTING" "MISSING"
  assert_status_for "SECURITY" "MISSING"
  assert_status_for "NOTICE" "MISSING"
  assert_status_for "CODE_OF_CONDUCT" "MISSING"
  assert_status_for "ONBOARDING" "MISSING"
}

@test "detection is case-insensitive and extension-insensitive" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'readme body\n' > "$fixture/readme"
  printf 'license body\n' > "$fixture/License.txt"
  printf 'contributing body\n' > "$fixture/CONTRIBUTING.rst"
  printf 'security body\n' > "$fixture/security.MD"
  printf 'notice body\n' > "$fixture/NOTICE"
  printf 'coc body\n' > "$fixture/code_of_conduct.md"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  assert_status_for "README" "PRESENT"
  assert_status_for "LICENSE" "PRESENT"
  assert_status_for "CONTRIBUTING" "PRESENT"
  assert_status_for "SECURITY" "PRESENT"
  assert_status_for "NOTICE" "PRESENT"
  assert_status_for "CODE_OF_CONDUCT" "PRESENT"
}

@test "ONBOARDING is satisfied by docs/tutorial*" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture/docs"
  printf 'tutorial body\n' > "$fixture/docs/tutorial.md"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  assert_status_for "ONBOARDING" "PRESENT"
}

@test "ONBOARDING is satisfied by a top-level TUTORIAL file, case-insensitively" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'tutorial body\n' > "$fixture/Tutorial.rst"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  assert_status_for "ONBOARDING" "PRESENT"
}

@test "ONBOARDING is satisfied by a quickstart file, case-insensitively" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'quickstart body\n' > "$fixture/QUICKSTART.md"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  assert_status_for "ONBOARDING" "PRESENT"
}

@test "prints exactly one line per expected name" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq "${#NAMES[@]}" ]
}

@test "exits 0 even when every name is missing" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
}

@test "reports MISSING for all 7 names on a nonexistent root" {
  run "$INVENTORY" "$BATS_TEST_TMPDIR/does-not-exist"

  [ "$status" -eq 0 ]
  for name in "${NAMES[@]}"; do
    assert_status_for "$name" "MISSING"
  done
}

@test "near-miss names are reported MISSING, not PRESENT" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'not quite a readme\n' > "$fixture/READMEISH"
  printf 'not quite a license\n' > "$fixture/LICENSE_NOTES"
  printf 'not quite a notice\n' > "$fixture/NOTICEABLE.md"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  assert_status_for "README" "MISSING"
  assert_status_for "LICENSE" "MISSING"
  assert_status_for "NOTICE" "MISSING"
}
