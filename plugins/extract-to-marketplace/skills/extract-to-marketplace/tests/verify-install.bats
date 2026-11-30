#!/usr/bin/env bats
# extract-to-marketplace/tests/verify-install.bats
#
# TDD tests for verify-install.sh, the independent-install verification
# step. This is the verification-integrity heart of the skill: a
# scaffolded plugin only counts as "installable" once a REAL
# `claude plugin marketplace add` + `claude plugin install` run has
# resolved it to a non-empty component inside an ISOLATED
# CLAUDE_CONFIG_DIR. Every fixture here is built fresh under
# $BATS_TEST_TMPDIR with neutral placeholder names (plugin-good,
# skill-good, ...) via the real scaffold-plugin.sh scaffolder — nothing
# here ever reads or writes the operator's real, default Claude config.
#
# Exit codes under test (see verify-install.sh header):
#   0 PASS, 1 FAILED, 2 SKIPPED — three distinct codes; a SKIPPED run must
#   never be mistaken for a PASS.
#
# The claude-present cases are gated on `command -v claude` so this suite
# degrades gracefully on a machine without the CLI, but the claude-absent
# (SKIPPED) case always runs by simulating absence through a scrubbed PATH
# — it never depends on whether claude happens to be installed here.

VERIFY="$BATS_TEST_DIRNAME/../scripts/verify-install.sh"
SCAFFOLD="$BATS_TEST_DIRNAME/../scripts/scaffold-plugin.sh"

# A PATH with claude's install location excluded. verify-install.sh's
# SKIPPED check runs before anything else, so no other tool needs to
# resolve on this PATH — only the shell itself (via the script's own
# #!/usr/bin/env bash shebang).
NO_CLAUDE_PATH="/usr/bin:/bin"

make_skill() {
  # $1 = dir to create, $2 = skill name used in the placeholder SKILL.md body
  mkdir -p "$1"
  printf '# %s\n\nPlaceholder skill body.\n' "$2" > "$1/SKILL.md"
}

# Extracts the isolated CLAUDE_CONFIG_DIR path verify-install.sh announces
# on stdout, from the last `run`'s captured $output.
isolated_cfg_dir() {
  printf '%s\n' "$output" | sed -n 's/.*CLAUDE_CONFIG_DIR=\([^ ]*\) .*/\1/p' | head -n1
}

@test "usage error when called with the wrong number of arguments exits FAILED, not SKIPPED or PASS" {
  run "$VERIFY"
  [ "$status" -eq 1 ]

  run "$VERIFY" "only-one-arg"
  [ "$status" -eq 1 ]
}

@test "with claude absent (simulated via a scrubbed PATH), prints a skip notice and exits the SKIPPED code, never 0-as-pass" {
  run env PATH="$NO_CLAUDE_PATH" "$VERIFY" "$BATS_TEST_TMPDIR/irrelevant-marketplace" "irrelevant-plugin"

  [ "$status" -eq 2 ]
  [ "$status" -ne 0 ]
  printf '%s\n' "$output" | grep -qi 'SKIPPED'
  printf '%s\n' "$output" | grep -qi 'claude is not on PATH'
}

@test "a nonexistent marketplace dir exits the FAILED code (claude-present only)" {
  if ! command -v claude >/dev/null 2>&1; then
    skip "claude not on PATH in this environment"
  fi

  run "$VERIFY" "$BATS_TEST_TMPDIR/does-not-exist-mp" "whatever-plugin"

  [ "$status" -eq 1 ]
  [ "$status" -ne 2 ]
  printf '%s\n' "$output" | grep -qi 'FAILED'
}

@test "a bogus plugin name against a real marketplace exits the FAILED code (claude-present only)" {
  if ! command -v claude >/dev/null 2>&1; then
    skip "claude not on PATH in this environment"
  fi

  marketplace="$BATS_TEST_TMPDIR/mp-bogus"
  skill="$BATS_TEST_TMPDIR/src-bogus/skill-bogus"
  make_skill "$skill" "skill-bogus"
  "$SCAFFOLD" "$marketplace" "plugin-bogus" "$skill" >/dev/null

  run "$VERIFY" "$marketplace" "plugin-does-not-exist"

  [ "$status" -eq 1 ]
  [ "$status" -ne 2 ]
  printf '%s\n' "$output" | grep -qi 'FAILED'
}

@test "a substring-named sibling plugin's SKILL.md cannot satisfy another plugin's own resolution check (regression for an unanchored -path match)" {
  # Regression test for the unanchored find -path "*$PLUGIN_NAME*/SKILL.md"
  # match: in a multi-plugin marketplace, a sibling plugin whose name
  # contains the target plugin's name as a substring (here "plugin-a" vs.
  # "plugin-a-extended") must never satisfy plugin-a's own non-empty
  # check. Stubs `claude` on PATH (ahead of any real one) so this is
  # deterministic and doesn't depend on a given `claude` version's actual
  # install-caching behavior (a real single `claude plugin install` only
  # ever caches the one requested plugin, confirmed by direct probing, so
  # a genuine two-plugin collision inside one isolated CLAUDE_CONFIG_DIR
  # can't otherwise be constructed from outside this script). The stub's
  # `plugin install` step lays down the real discovered isolated-config
  # layout confirmed by that same probing
  # (plugins/cache/<marketplace>/<plugin>/<version>/skills/<skill>/SKILL.md)
  # for the target plugin WITHOUT its own SKILL.md (simulating "installed
  # but resolved empty"), plus a substring-sibling plugin's tree WITH a
  # SKILL.md already present in the same isolated config.
  stub_dir="$BATS_TEST_TMPDIR/stub-bin"
  mkdir -p "$stub_dir"
  cat > "$stub_dir/claude" <<'STUB'
#!/usr/bin/env bash
set -u
case "$1 $2" in
  "plugin marketplace")
    exit 0
    ;;
  "plugin install")
    plugin_at_mp="$3"
    plugin="${plugin_at_mp%@*}"
    base="$CLAUDE_CONFIG_DIR/plugins/cache/mp/$plugin/0.0.1/skills/$plugin"
    mkdir -p "$base"
    sibling="$CLAUDE_CONFIG_DIR/plugins/cache/mp/${plugin}-extended/0.0.1/skills/${plugin}-extended"
    mkdir -p "$sibling"
    printf '# sibling\n' > "$sibling/SKILL.md"
    printf '{"command":"install","outcome":"ok","plugin":"%s"}\n' "$plugin_at_mp"
    exit 0
    ;;
  *)
    exit 1
    ;;
esac
STUB
  chmod +x "$stub_dir/claude"

  marketplace="$BATS_TEST_TMPDIR/mp-substring"
  mkdir -p "$marketplace/.claude-plugin"
  printf '{"name": "mp"}\n' > "$marketplace/.claude-plugin/marketplace.json"

  run env PATH="$stub_dir:$PATH" "$VERIFY" "$marketplace" "plugin-a"

  [ "$status" -eq 1 ]
  printf '%s\n' "$output" | grep -qi 'FAILED'
  ! printf '%s\n' "$output" | grep -qi 'PASS'
}

@test "a well-formed fixture plugin installs non-empty in an isolated CLAUDE_CONFIG_DIR, exits PASS, and the isolated config is torn down afterward (claude-present only)" {
  if ! command -v claude >/dev/null 2>&1; then
    skip "claude not on PATH in this environment"
  fi

  marketplace="$BATS_TEST_TMPDIR/mp-good"
  skill="$BATS_TEST_TMPDIR/src-good/skill-good"
  make_skill "$skill" "skill-good"
  "$SCAFFOLD" "$marketplace" "plugin-good" "$skill" >/dev/null

  run "$VERIFY" "$marketplace" "plugin-good"

  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | grep -qi 'PASS'

  # Isolation evidence: the run announced a throwaway CLAUDE_CONFIG_DIR
  # and that directory no longer exists once the run finished — proving
  # the trap tore it down and the entire install happened inside it. This
  # is the safe way to show the operator's real, default Claude config
  # was never touched, without this test itself reading or mutating it.
  cfg_dir="$(isolated_cfg_dir)"
  [ -n "$cfg_dir" ]
  [ ! -e "$cfg_dir" ]
}
