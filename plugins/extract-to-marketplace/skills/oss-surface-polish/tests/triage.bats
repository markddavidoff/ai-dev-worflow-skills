#!/usr/bin/env bats
# oss-surface-polish/tests/triage.bats
#
# TDD tests for triage.sh, the public-surface-file quality triage. Every
# fixture is built fresh under $BATS_TEST_TMPDIR (a bats-core-managed
# per-test tmp dir) — nothing here ever scans this repo.
#
# triage.sh is self-contained: it re-detects which surface files are
# present itself, rather than shelling out to inventory.sh, and never
# relies on inventory.sh's exit code (inventory.sh always exits 0, even on
# a bad root, so it can never signal anything to triage.sh).
#
# Output contract under test, per oss-surface-polish/triage-checklist.md:
#   TRIAGE<TAB>name<TAB>gap   per failed heuristic
# Exit status is non-zero iff at least one gap was emitted; a clean run
# prints nothing and exits 0.

TRIAGE="$BATS_TEST_DIRNAME/../scripts/triage.sh"
TAB=$'\t'

@test "flags a stub README as thin" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'one line\n' > "$fixture/README.md"

  run "$TRIAGE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q "TRIAGE${TAB}README"
}

@test "flags a README lacking a quickstart heading" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/README.md" <<'EOF'
# Example Project

This project does one thing and does it well. It has been used in
production for several years and has a small, focused codebase.

## Features

- Does the one thing
- Does it reliably
- Has tests

## License

MIT
EOF

  run "$TRIAGE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q "TRIAGE${TAB}README"
  printf '%s\n' "$output" | grep -qi "quickstart"
}

@test "passes a complete README" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/README.md" <<'EOF'
# Example Project

This project does one thing and does it well.

## Quickstart

    git clone <repo>
    cd example-project
    make run

You should see "hello, world" printed to the terminal.

## Features

- Does the one thing
- Does it reliably
- Has tests

## License

MIT
EOF

  run "$TRIAGE" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "flags a stub CONTRIBUTING as thin" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  printf 'TODO\n' > "$fixture/CONTRIBUTING.md"

  run "$TRIAGE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q "TRIAGE${TAB}CONTRIBUTING"
}

@test "flags a SECURITY file with no disclosure contact" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/SECURITY.md" <<'EOF'
# Security Policy

We take security seriously and investigate every report that reaches us,
regardless of how it arrives. Our team reviews incoming notices during
business hours and prioritizes anything that looks like a real issue.

We also run periodic internal audits and keep dependencies up to date,
and we will look into any report you send us through whatever channel
reaches us, eventually, probably.
EOF

  run "$TRIAGE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q "TRIAGE${TAB}SECURITY"
  printf '%s\n' "$output" | grep -qi "disclosure contact"
}

@test "passes a complete SECURITY file" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"
  cat > "$fixture/SECURITY.md" <<'EOF'
# Security Policy

## Reporting a vulnerability

Email security@example.com with a description, reproduction steps, and the
affected version. Do not open a public issue for a security report.

## What to expect

We acknowledge reports within five business days and follow up with a fix
or mitigation plan once the issue is confirmed.
EOF

  run "$TRIAGE" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "clean fixture with no surface files is silent and exits 0" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  mkdir -p "$fixture"

  run "$TRIAGE" "$fixture"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "non-existent root is silent and exits 0" {
  run "$TRIAGE" "$BATS_TEST_TMPDIR/does-not-exist"

  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
