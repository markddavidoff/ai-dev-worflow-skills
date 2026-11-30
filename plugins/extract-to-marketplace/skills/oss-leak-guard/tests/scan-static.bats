#!/usr/bin/env bats
# oss-leak-guard/tests/scan-static.bats
#
# TDD tests for scan-static.sh, the deterministic static path/ref/symlink
# leak scanner. Every fixture is built fresh under $BATS_TEST_TMPDIR (a
# bats-core-managed per-test tmp dir) — nothing here ever scans this repo.
#
# Output contract under test: each finding is one line to stdout of the form
#   CATEGORY<TAB>path<TAB>line<TAB>detail
# exit non-zero iff at least one finding was emitted; a clean run prints
# nothing and exits 0.

SCAN_STATIC="$BATS_TEST_DIRNAME/../scripts/scan-static.sh"
TAB=$'\t'

# Assert that $output contains a line starting with "<category><TAB><path><TAB><line><TAB>"
# (detail is intentionally left unconstrained). Uses fixed-string search so the
# tmp fixture path never gets misread as a regex.
assert_finding() {
  local category="$1" path="$2" line="$3"
  local needle="${category}${TAB}${path}${TAB}${line}${TAB}"
  printf '%s\n' "$output" | grep -F -q -- "$needle"
}

refute_finding_for_path() {
  local category="$1" path="$2"
  local needle="${category}${TAB}${path}${TAB}"
  ! printf '%s\n' "$output" | grep -F -q -- "$needle"
}

@test "flags /Users and ~/work paths but not /usr or /etc" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
see /Users/mark/x for details
backup lives at ~/work/y
system binary is /usr/bin/env
EOF

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -ne 0 ]
  assert_finding "ABS_PATH" "$fixture/notes.txt" "1"
  assert_finding "ABS_PATH" "$fixture/notes.txt" "2"
  # line 3 (/usr/bin/env) must never be flagged as ABS_PATH
  refute_finding_for_path "ABS_PATH" "$fixture/notes.txt"$'\t''3'
  # and the literal /usr/bin path never shows up as a finding at all
  ! printf '%s\n' "$output" | grep -F -q -- "/usr/bin"
}

@test "flags tracker refs and internal urls" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
we filed issue #42 to track this
ticket LIN-123 needs review
see JIRA-9 for context
internal docs at https://internal.corp.example/path
EOF

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -ne 0 ]
  assert_finding "TRACKER_REF" "$fixture/notes.txt" "1"
  assert_finding "TRACKER_REF" "$fixture/notes.txt" "2"
  assert_finding "TRACKER_REF" "$fixture/notes.txt" "3"
  assert_finding "INTERNAL_URL" "$fixture/notes.txt" "4"
}

@test "flags absolute and into-tooling symlinks, not benign relative ones" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  ln -s "/abs/target" "$fixture/link-absolute"
  ln -s "/Users/mark/work/tooling/x" "$fixture/link-into-tooling"
  printf 'hello world\n' > "$fixture/sibling.txt"
  ln -s "./sibling.txt" "$fixture/link-benign"

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q -- "SYMLINK${TAB}${fixture}/link-absolute${TAB}"
  printf '%s\n' "$output" | grep -F -q -- "SYMLINK${TAB}${fixture}/link-into-tooling${TAB}"
  ! printf '%s\n' "$output" | grep -F -q -- "SYMLINK${TAB}${fixture}/link-benign${TAB}"
}

@test "clean tree prints nothing and exits 0" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
just some ordinary text
nothing sensitive to see here
EOF

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "does not flag standard-token hyphenated ids as TRACKER_REF" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
UTF-8 encoding is used throughout
checksums use SHA-256 hashes
licensed under GPL-3.0
dates follow ISO-8601
licensed under BSD-3-Clause
licensed under Apache-2.0
EOF

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "still flags non-standard tracker-ref-shaped tokens as TRACKER_REF" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
ticket LIN-123 needs review
see JIRA-9 for context
tracked as PROJ-456
noted under ABC-7
EOF

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -ne 0 ]
  assert_finding "TRACKER_REF" "$fixture/notes.txt" "1"
  assert_finding "TRACKER_REF" "$fixture/notes.txt" "2"
  assert_finding "TRACKER_REF" "$fixture/notes.txt" "3"
  assert_finding "TRACKER_REF" "$fixture/notes.txt" "4"
}

@test "flags /root/, Windows user paths, and UNC paths as ABS_PATH" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
see /root/secret for the key
config lives at C:\Users\bob\x
share is at \\host\share
system binary is /usr/bin/env
hosts file is /etc/hosts
EOF

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -ne 0 ]
  assert_finding "ABS_PATH" "$fixture/notes.txt" "1"
  assert_finding "ABS_PATH" "$fixture/notes.txt" "2"
  assert_finding "ABS_PATH" "$fixture/notes.txt" "3"
  refute_finding_for_path "ABS_PATH" "$fixture/notes.txt"$'\t''4'
  refute_finding_for_path "ABS_PATH" "$fixture/notes.txt"$'\t''5'
}

@test "excludes .git, node_modules, __pycache__ and *.pyc from scanning" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture/.git" "$fixture/node_modules" "$fixture/__pycache__"
  printf '/Users/mark/git-internal\n' > "$fixture/.git/config"
  printf '/Users/mark/nm-internal\n' > "$fixture/node_modules/leak.js"
  printf '/Users/mark/pycache-internal\n' > "$fixture/__pycache__/leak.txt"
  printf '/Users/mark/pyc-internal\n' > "$fixture/compiled.pyc"

  run "$SCAN_STATIC" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
