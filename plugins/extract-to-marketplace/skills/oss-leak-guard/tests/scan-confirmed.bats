#!/usr/bin/env bats
# oss-leak-guard/tests/scan-confirmed.bats
#
# TDD tests for scan-confirmed.sh, the enforcement scanner that checks a
# tree against an operator-confirmed blocklist (see discover-vocab.sh for
# the advisory heuristic that feeds candidates into that blocklist). Every
# fixture is built fresh under $BATS_TEST_TMPDIR (a bats-core-managed
# per-test tmp dir) — nothing here ever scans this repo, and every blocklist
# term used below is an obviously-fake test fixture value.
#
# Output contract under test: each finding is one line to stdout of the form
#   CATEGORY<TAB>path<TAB>line<TAB>detail
# exit non-zero iff at least one finding was emitted. An absent or empty
# blocklist is NOT a finding: skip notice, exit 0. A clean run (blocklist
# present, nothing matches) prints nothing and exits 0.

SCAN_CONFIRMED="$BATS_TEST_DIRNAME/../scripts/scan-confirmed.sh"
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

@test "flags a confirmed common-word term" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'term:Atlas\n' > "$fixture/.oss-leak-guard.blocklist"
  cat > "$fixture/notes.txt" <<'EOF'
the Atlas rollout is scheduled for next week
nothing else of interest here
EOF

  run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -ne 0 ]
  assert_finding "DOMAIN_VOCAB" "$fixture/notes.txt" "1"
  refute_finding_for_path "DOMAIN_VOCAB" "$fixture/notes.txt"$'\t''2'
}

@test "flags files matching a withheld glob" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture/fixtures/private" "$fixture/fixtures/public"
  printf 'glob:fixtures/private/**\n' > "$fixture/.oss-leak-guard.blocklist"
  printf '{"secret": true}\n' > "$fixture/fixtures/private/secret.json"
  printf '{"ok": true}\n' > "$fixture/fixtures/public/open.json"

  run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q -- "WITHHELD_ASSET${TAB}${fixture}/fixtures/private/secret.json${TAB}"
  ! printf '%s\n' "$output" | grep -F -q -- "WITHHELD_ASSET${TAB}${fixture}/fixtures/public/open.json${TAB}"
}

@test "absent blocklist exits 0 with skip notice" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'just some ordinary text\n' > "$fixture/notes.txt"

  run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -eq 0 ]
  [ -n "$output" ]
  # the skip notice is not a finding: no tab-delimited finding line present
  ! printf '%s\n' "$output" | grep -qE "^[A-Z_]+${TAB}"
}

@test "empty blocklist exits 0 with skip notice" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  : > "$fixture/.oss-leak-guard.blocklist"
  printf 'just some ordinary text\n' > "$fixture/notes.txt"

  run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -eq 0 ]
  [ -n "$output" ]
  ! printf '%s\n' "$output" | grep -qE "^[A-Z_]+${TAB}"
}

@test "clean run with a non-empty blocklist prints nothing and exits 0" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'term:Zorblax\nglob:fixtures/private/**\n' > "$fixture/.oss-leak-guard.blocklist"
  printf 'ordinary text with no matches at all\n' > "$fixture/notes.txt"

  run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "blocklist path is overridable via env var" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'term:Snurkle\n' > "$BATS_TEST_TMPDIR/custom.blocklist"
  printf 'the Snurkle service is deprecated\n' > "$fixture/notes.txt"

  OSS_LEAK_GUARD_BLOCKLIST_FILE="$BATS_TEST_TMPDIR/custom.blocklist" run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -ne 0 ]
  assert_finding "DOMAIN_VOCAB" "$fixture/notes.txt" "1"
}

@test "blocklist path is overridable via explicit second argument" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'term:Wibbleflux\n' > "$BATS_TEST_TMPDIR/custom.blocklist"
  printf 'the Wibbleflux migration finished\n' > "$fixture/notes.txt"

  run "$SCAN_CONFIRMED" "$fixture" "$BATS_TEST_TMPDIR/custom.blocklist"

  [ "$status" -ne 0 ]
  assert_finding "DOMAIN_VOCAB" "$fixture/notes.txt" "1"
}

@test "excludes .git, node_modules, __pycache__ and *.pyc from matching" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture/.git" "$fixture/node_modules" "$fixture/__pycache__"
  printf 'term:Atlas\nglob:**/leak.marker\n' > "$fixture/.oss-leak-guard.blocklist"
  printf 'Atlas lives in git config\n' > "$fixture/.git/config"
  printf 'Atlas lives in node_modules\n' > "$fixture/node_modules/leak.js"
  printf 'Atlas lives in pycache\n' > "$fixture/__pycache__/leak.txt"
  printf 'Atlas lives in a pyc\n' > "$fixture/compiled.pyc"
  : > "$fixture/.git/leak.marker"
  : > "$fixture/node_modules/leak.marker"

  run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "ignores blank lines and comment lines in the blocklist" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/.oss-leak-guard.blocklist" <<'EOF'
# this is a comment line

term:Atlas

EOF
  printf 'the Atlas rollout is scheduled\n' > "$fixture/notes.txt"

  run "$SCAN_CONFIRMED" "$fixture"

  [ "$status" -ne 0 ]
  assert_finding "DOMAIN_VOCAB" "$fixture/notes.txt" "1"
}
