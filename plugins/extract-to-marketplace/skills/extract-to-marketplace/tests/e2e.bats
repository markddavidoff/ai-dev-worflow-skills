#!/usr/bin/env bats
# extract-to-marketplace/tests/e2e.bats
#
# End-to-end integration test for the extract-to-marketplace skill: ONE
# fixture monorepo subset driven through the full real script chain —
# analyze-deps.sh -> vendor.sh -> propose-groups.sh -> scaffold-plugin.sh ->
# verify-install.sh — using each script's real documented contract (see its
# own header + its per-script tests/*.bats suite). No script is modified,
# mocked, or re-implemented here; this test only orchestrates them, the way
# an operator driving the skill by hand would.
#
# Fixture shape (built fresh under $BATS_TEST_TMPDIR by build_fixture_repo,
# neutral placeholder names only — no real repo/person names, no absolute
# /Users, /home, or ~ literals):
#
#   repo/skill-a/SKILL.md   mentions skill-b (mutual skill-ref) and the
#                           external-deps.toml pattern string
#   repo/skill-a/shared     symlink -> ../shared-lib
#   repo/skill-b/SKILL.md   mentions skill-a (mutual skill-ref)
#   repo/skill-b/shared     symlink -> ../shared-lib
#   repo/shared-lib/util.sh the shared lib — referenced by BOTH skills via
#                           their symlink, but NOT itself in the selected
#                           subset (repo/skill-a, repo/skill-b)
#   repo/external-deps.toml one external dependency entry, referenced by
#                           skill-a's SKILL.md text
#
# The selected subset passed to every script below is (skill-a, skill-b)
# only. shared-lib is an outside-subset dependency that must be
# vendor-approved to make the extracted bundle self-contained.

ANALYZE="$BATS_TEST_DIRNAME/../scripts/analyze-deps.sh"
VENDOR="$BATS_TEST_DIRNAME/../scripts/vendor.sh"
PROPOSE="$BATS_TEST_DIRNAME/../scripts/propose-groups.sh"
SCAFFOLD="$BATS_TEST_DIRNAME/../scripts/scaffold-plugin.sh"
VERIFY="$BATS_TEST_DIRNAME/../scripts/verify-install.sh"

TAB=$'\t'

abspath() { ( cd "$1" && pwd ); }

# $1 = haystack text (a saved $output snapshot), $2 = exact expected line
has_line() {
  printf '%s\n' "$1" | grep -F -q -x -- "$2"
}

# Builds the fixture monorepo subset at $1 (a not-yet-existing directory):
# two mutually-referencing skills + one shared lib (symlinked from both,
# the normal cross-skill-reference shape analyze-deps.sh/vendor.sh document
# and their own per-script bats suites already cover) + one
# external-deps.toml entry.
build_fixture_repo() {
  local repo="$1"
  mkdir -p "$repo/skill-a" "$repo/skill-b" "$repo/shared-lib"

  cat > "$repo/skill-a/SKILL.md" <<'EOF'
# skill-a

Works together with skill-b on a shared workflow, and also talks to
example-external-service for lookups.
EOF

  cat > "$repo/skill-b/SKILL.md" <<'EOF'
# skill-b

Works together with skill-a on a shared workflow.
EOF

  printf 'echo util\n' > "$repo/shared-lib/util.sh"
  ln -s "../shared-lib" "$repo/skill-a/shared"
  ln -s "../shared-lib" "$repo/skill-b/shared"

  cat > "$repo/external-deps.toml" <<'EOF'
[[dependency]]
id = "example"
pattern = "example-external-service"
EOF
}

@test "full chain: analyze-deps -> vendor(approved) -> propose-groups -> scaffold-plugin -> verify-install" {
  repo="$BATS_TEST_TMPDIR/repo-happy"
  build_fixture_repo "$repo"
  repo_abs="$(abspath "$repo")"

  # ---- (1) analyze-deps: mutual skill-ref + shared lib outside-subset ----
  run "$ANALYZE" "$repo" "$repo/skill-a" "$repo/skill-b"
  [ "$status" -eq 0 ]
  graph_output="$output"

  has_line "$graph_output" "skill-a${TAB}skill-ref${TAB}inside-subset${TAB}${repo_abs}/skill-b"
  has_line "$graph_output" "skill-b${TAB}skill-ref${TAB}inside-subset${TAB}${repo_abs}/skill-a"
  has_line "$graph_output" "skill-a${TAB}symlink${TAB}outside-subset${TAB}${repo_abs}/shared-lib"
  has_line "$graph_output" "skill-b${TAB}symlink${TAB}outside-subset${TAB}${repo_abs}/shared-lib"
  has_line "$graph_output" "skill-a${TAB}external-dep${TAB}outside-repo${TAB}example-external-service"

  graph_file="$BATS_TEST_TMPDIR/graph-happy.tsv"
  printf '%s\n' "$graph_output" > "$graph_file"

  # ---- (2) vendor: shared lib + external dep both approved -> fully
  # self-contained bundle, real (non-symlink) copies ----
  staging="$BATS_TEST_TMPDIR/staging-happy"
  mkdir -p "$staging"
  cp -R "$repo/skill-a" "$staging/skill-a"
  cp -R "$repo/skill-b" "$staging/skill-b"
  staging_abs="$(abspath "$staging")"

  approved="$BATS_TEST_TMPDIR/approved-happy.txt"
  printf '%s\n' "${repo_abs}/shared-lib" "example-external-service" > "$approved"

  run "$VENDOR" "$repo" "$staging" "$approved"
  [ "$status" -eq 0 ]
  vendor_output="$output"

  ! printf '%s\n' "$vendor_output" | grep -qF "UNMET"
  has_line "$vendor_output" "VENDORED${TAB}${repo_abs}/shared-lib${TAB}${staging_abs}/shared-lib"
  has_line "$vendor_output" "VENDORED${TAB}${repo_abs}/shared-lib${TAB}${staging_abs}/skill-a/shared"
  has_line "$vendor_output" "VENDORED${TAB}${repo_abs}/shared-lib${TAB}${staging_abs}/skill-b/shared"

  [ -e "$staging_abs/shared-lib/util.sh" ]
  [ ! -L "$staging_abs/shared-lib/util.sh" ]
  [ ! -L "$staging_abs/skill-a/shared" ]
  [ -e "$staging_abs/skill-a/shared/util.sh" ]
  [ ! -L "$staging_abs/skill-a/shared/util.sh" ]
  [ ! -L "$staging_abs/skill-b/shared" ]
  [ -e "$staging_abs/skill-b/shared/util.sh" ]
  [ ! -L "$staging_abs/skill-b/shared/util.sh" ]

  # ---- (3) propose-groups: skill-a and skill-b land in ONE group ----
  run "$PROPOSE" "$graph_file"
  [ "$status" -eq 0 ]
  group_a="$(printf '%s\n' "$output" | awk -F'\t' '$3 == "skill-a" { print $2 }')"
  group_b="$(printf '%s\n' "$output" | awk -F'\t' '$3 == "skill-b" { print $2 }')"
  [ -n "$group_a" ]
  [ -n "$group_b" ]
  [ "$group_a" = "$group_b" ]

  # ---- (4) scaffold-plugin: lays out the plugin from the vendored, now
  # self-contained skill dirs, and writes a valid marketplace.json ----
  marketplace="$BATS_TEST_TMPDIR/marketplace-happy"
  run "$SCAFFOLD" "$marketplace" "plugin-happy" "$staging_abs/skill-a" "$staging_abs/skill-b"
  [ "$status" -eq 0 ]
  has_line "$output" "PLUGIN${TAB}plugin-happy${TAB}${marketplace}/plugins/plugin-happy"

  [ -f "$marketplace/plugins/plugin-happy/skills/skill-a/SKILL.md" ]
  [ -f "$marketplace/plugins/plugin-happy/skills/skill-b/SKILL.md" ]
  # the vendored shared lib rode along inside each skill dir, so the
  # scaffolded plugin is self-contained too — no dangling symlink.
  [ -e "$marketplace/plugins/plugin-happy/skills/skill-a/shared/util.sh" ]
  [ ! -L "$marketplace/plugins/plugin-happy/skills/skill-a/shared/util.sh" ]
  [ -e "$marketplace/plugins/plugin-happy/skills/skill-b/shared/util.sh" ]
  [ ! -L "$marketplace/plugins/plugin-happy/skills/skill-b/shared/util.sh" ]

  mp_json="$marketplace/.claude-plugin/marketplace.json"
  [ -f "$mp_json" ]
  python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
assert isinstance(d.get("plugins"), list), "plugins is not a list: %r" % (d.get("plugins"),)
entries = [p for p in d["plugins"] if p.get("name") == "plugin-happy"]
assert len(entries) == 1, "expected exactly one plugin-happy entry, got %r" % (entries,)
assert entries[0]["source"] == "./plugins/plugin-happy", entries[0]
' "$mp_json"

  # ---- (5) verify-install: real isolated `claude plugin` install (gated
  # on `claude` being on PATH — this is NOT a pass if the real install
  # never ran; see verify-install.sh's own SKIPPED contract) ----
  if command -v claude >/dev/null 2>&1; then
    run "$VERIFY" "$marketplace" "plugin-happy"
    [ "$status" -eq 0 ]
    printf '%s\n' "$output" | grep -qi 'PASS'
  else
    skip "claude not on PATH in this environment — real-install step NOT run (would be SKIPPED, not a pass)"
  fi
}

@test "declined-lib variant: vendor without shared-lib approval reports UNMET and exits non-zero" {
  repo="$BATS_TEST_TMPDIR/repo-declined"
  build_fixture_repo "$repo"
  repo_abs="$(abspath "$repo")"

  staging="$BATS_TEST_TMPDIR/staging-declined"
  mkdir -p "$staging"
  cp -R "$repo/skill-a" "$staging/skill-a"
  cp -R "$repo/skill-b" "$staging/skill-b"
  staging_abs="$(abspath "$staging")"

  approved="$BATS_TEST_TMPDIR/approved-declined.txt"
  printf '# nothing approved\n' > "$approved"

  run "$VENDOR" "$repo" "$staging" "$approved"

  [ "$status" -ne 0 ]
  has_line "$output" "UNMET${TAB}${repo_abs}/shared-lib"

  # declined dependency must never be silently shipped
  [ ! -e "$staging_abs/shared-lib" ]
  [ -L "$staging_abs/skill-a/shared" ]
  [ -L "$staging_abs/skill-b/shared" ]
  ! printf '%s\n' "$output" | grep -qF "VENDORED"
}
