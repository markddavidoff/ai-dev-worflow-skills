#!/usr/bin/env bats
# oss-leak-guard/tests/e2e.bats
#
# End-to-end integration test across BOTH finished skills: oss-leak-guard and
# oss-surface-polish. Exercises gate.sh (the leak-guard fail-closed gate) and
# inventory.sh / triage.sh (the surface-polish report + triage) against one
# fixture repo, to prove the pieces integrate rather than just unit-pass in
# isolation.
#
# Every fixture is built fresh under $BATS_TEST_TMPDIR — nothing here ever
# scans or touches this repo. Planted "leak" terms/paths are deliberately
# fake (e.g. "Zorblax") — never a real private path or project name.

GATE="$BATS_TEST_DIRNAME/../scripts/gate.sh"
INVENTORY="$BATS_TEST_DIRNAME/../../oss-surface-polish/scripts/inventory.sh"
TRIAGE="$BATS_TEST_DIRNAME/../../oss-surface-polish/scripts/triage.sh"
TAB=$'\t'

# build_fixture <dir>
# A repo with three planted leaks (one per oss-leak-guard category this test
# exercises) and a thin public surface (a 1-line stub README, no LICENSE):
#   - ABS_PATH:        a /Users/... path inside leak-notes.txt
#   - DOMAIN_VOCAB:    the confirmed term "Zorblax" inside plans.txt,
#                      enforced via a .oss-leak-guard.blocklist "term:" entry
#   - WITHHELD_ASSET:  assets/zorblax-internal.bin, matched by a "glob:"
#                      entry in the same blocklist
build_fixture() {
  local dir="$1"
  mkdir -p "$dir/assets"
  printf 'see /Users/zorblax/projects/secret-app for details\n' > "$dir/leak-notes.txt"
  printf 'The Zorblax rollout is scheduled for next quarter.\n' > "$dir/plans.txt"
  printf 'internal asset placeholder, not for public release\n' > "$dir/assets/zorblax-internal.bin"
  cat > "$dir/.oss-leak-guard.blocklist" <<'EOF'
term:Zorblax
glob:assets/zorblax-internal.bin
EOF
  printf 'Stub project README.\n' > "$dir/README.md"
  # Deliberately no LICENSE file.
}

# sanitize_fixture <dir>
# Removes/neutralizes all three planted leaks, without touching the public
# surface (README/LICENSE) — those are a separate concern from leak-guard.
sanitize_fixture() {
  local dir="$1"
  printf 'see the project docs for details\n' > "$dir/leak-notes.txt"
  printf 'The rollout is scheduled for next quarter.\n' > "$dir/plans.txt"
  rm -f "$dir/assets/zorblax-internal.bin"
}

@test "e2e: gate fails closed on a fixture with all three planted leaks and names each one" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  build_fixture "$fixture"

  run "$GATE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q -- "[ABS_PATH]"
  printf '%s\n' "$output" | grep -F -q -- "[DOMAIN_VOCAB]"
  printf '%s\n' "$output" | grep -F -q -- "[WITHHELD_ASSET]"
  printf '%s\n' "$output" | grep -F -q -- "$fixture/leak-notes.txt"
  printf '%s\n' "$output" | grep -F -q -- "$fixture/plans.txt"
  printf '%s\n' "$output" | grep -F -q -- "$fixture/assets/zorblax-internal.bin"
}

@test "e2e: gate exits 0 (\"no leaks\") once the planted leaks are sanitized" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  build_fixture "$fixture"

  # Confirm the dirty baseline before sanitizing, so a pass here can't be
  # mistaken for "the gate never looked."
  run "$GATE" "$fixture"
  [ "$status" -ne 0 ]

  sanitize_fixture "$fixture"

  run "$GATE" "$fixture"

  [ "$status" -eq 0 ]
  [ "$output" = "no leaks" ]
}

@test "e2e: inventory reports the missing LICENSE on the same fixture" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  build_fixture "$fixture"

  run "$INVENTORY" "$fixture"

  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -F -q -x -- "MISSING${TAB}LICENSE"
}

@test "e2e: triage flags the stub README on the same fixture" {
  fixture="$BATS_TEST_TMPDIR/fixture"
  build_fixture "$fixture"

  run "$TRIAGE" "$fixture"

  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -F -q -- "TRIAGE${TAB}README"
}
