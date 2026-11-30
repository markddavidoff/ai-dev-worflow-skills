#!/usr/bin/env bats
# oss-leak-guard/tests/discover-vocab.bats
#
# TDD tests for discover-vocab.sh, the advisory domain-vocabulary discovery
# heuristic. Every fixture is built fresh under $BATS_TEST_TMPDIR (a
# bats-core-managed per-test tmp dir) — nothing here ever scans this repo.
#
# Output contract under test: one ranked candidate per line to stdout, high
# to low score, as "SCORE<TAB>TERM". Advisory only — ALWAYS exits 0,
# regardless of whether any candidates were found. This is the one scanner
# in this skill exempt from the "non-zero iff findings" contract.

DISCOVER_VOCAB="$BATS_TEST_DIRNAME/../scripts/discover-vocab.sh"
TAB=$'\t'

@test "surfaces a repeated made-up codename near the top" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture/docs"
  cat > "$fixture/docs/one.txt" <<'EOF'
the project team reviewed the code and ran the tests here today
Zorblax appears in this ordinary sentence about the system
the server handled the request and the client processed the response
Zorblax shows up again in another ordinary sentence about the build
the documentation explains the workflow and the release process
Zorblax is repeated here as well in the ordinary text
EOF
  cat > "$fixture/docs/two.txt" <<'EOF'
Zorblax keeps appearing throughout this ordinary fixture text
the readme covers the setup and the configuration steps
Zorblax is mentioned once more near the end of the fixture
Snurkle appears exactly one single time in this fixture
the changelog lists the fixes and the features added
EOF

  run "$DISCOVER_VOCAB" "$fixture"

  [ "$status" -eq 0 ]
  zorblax_line=$(printf '%s\n' "$output" | grep -n -F -- "Zorblax" | head -1 | cut -d: -f1)
  snurkle_line=$(printf '%s\n' "$output" | grep -n -F -- "Snurkle" | head -1 | cut -d: -f1)
  [ -n "$zorblax_line" ]
  [ -n "$snurkle_line" ]
  # lower line number = ranked higher (closer to the top of the high-to-low list)
  [ "$zorblax_line" -lt "$snurkle_line" ]
}

@test "does not surface baseline words" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
Database Database Database Database Database
the database stores the records and the database handles the queries
Wibbleflux Wibbleflux Wibbleflux
EOF

  run "$DISCOVER_VOCAB" "$fixture"

  [ "$status" -eq 0 ]
  # "database" is a baseline word — must never surface, however frequent,
  # in any casing. Guard against a vacuous pass (e.g. a crash producing
  # empty output) by also requiring the companion candidate to appear.
  ! printf '%s\n' "$output" | grep -qi -- "database"
  printf '%s\n' "$output" | grep -F -q -- "Wibbleflux"
}

@test "always exits 0 on a tree with no candidates" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/notes.txt" <<'EOF'
just some ordinary text about the project and the tests
EOF

  run "$DISCOVER_VOCAB" "$fixture"

  [ "$status" -eq 0 ]
}
