#!/usr/bin/env bats
# extract-to-marketplace/tests/analyze-deps.bats
#
# TDD tests for analyze-deps.sh, the dependency-graph analyzer. Every fixture
# is a throwaway monorepo built fresh under $BATS_TEST_TMPDIR with neutral
# placeholder names (skill-a, skill-b, shared-lib) — nothing here ever scans
# this repo itself.
#
# Output contract under test: one line per finding, tab-delimited, to stdout:
#   <skill>\t<ref-kind>\t<class>\t<target>
# ref-kind in skill-ref|shared-lib|script|agent|persona|command|external-dep|symlink
# class in inside-subset|outside-subset|outside-repo. Always exits 0 (report,
# not a gate).

ANALYZE="$BATS_TEST_DIRNAME/../scripts/analyze-deps.sh"
TAB=$'\t'

# Resolve the same way the script does, so expected target paths match
# exactly regardless of how the OS presents the tmpdir (e.g. a symlinked
# /tmp on macOS).
abspath() { ( cd "$1" && pwd ); }

has_line() {
  # $1 = the exact expected line (already tab-joined)
  printf '%s\n' "$output" | grep -F -q -x -- "$1"
}

@test "classifies a reference to another selected skill as inside-subset" {
  repo="$BATS_TEST_TMPDIR/repo1"
  mkdir -p "$repo/skill-a" "$repo/skill-b/scripts"
  printf '# skill-a\nSee skill-b/scripts/helper.sh for the shared helper.\n' > "$repo/skill-a/SKILL.md"
  printf '# skill-b\n' > "$repo/skill-b/SKILL.md"
  printf 'echo helper\n' > "$repo/skill-b/scripts/helper.sh"
  repo_abs="$(abspath "$repo")"

  run "$ANALYZE" "$repo" "$repo/skill-a" "$repo/skill-b"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}skill-ref${TAB}inside-subset${TAB}${repo_abs}/skill-b/scripts/helper.sh"
}

@test "classification stays correct when run explicitly under bash (bash 3.2 forward-compat)" {
  # Regression guard for the declare -A bash-4+ dependency: this script may
  # ship inside a published plugin and run on stock macOS bash 3.2, where
  # `declare -A` fails and an unguarded associative-array write silently
  # falls back to arithmetic indexing instead of erroring — corrupting
  # skill-ref/shared-lib classification instead of failing loudly. Running
  # explicitly via /bin/bash (bash 3.2.57 on stock macOS) rather than
  # whatever /usr/bin/env resolves to is what would have caught that.
  [ -x /bin/bash ] || skip "no /bin/bash on this system"

  repo="$BATS_TEST_TMPDIR/repo9"
  mkdir -p "$repo/skill-a" "$repo/skill-b/scripts"
  printf '# skill-a\nSee skill-b/scripts/helper.sh for the shared helper.\n' > "$repo/skill-a/SKILL.md"
  printf '# skill-b\n' > "$repo/skill-b/SKILL.md"
  printf 'echo helper\n' > "$repo/skill-b/scripts/helper.sh"
  repo_abs="$(abspath "$repo")"

  run /bin/bash "$ANALYZE" "$repo" "$repo/skill-a" "$repo/skill-b"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}skill-ref${TAB}inside-subset${TAB}${repo_abs}/skill-b/scripts/helper.sh"
}

@test "classifies a shared lib used by a selected skill but not selected as outside-subset" {
  repo="$BATS_TEST_TMPDIR/repo2"
  mkdir -p "$repo/skill-a" "$repo/shared-lib"
  printf '# skill-a\nsource shared-lib/util.sh\n' > "$repo/skill-a/SKILL.md"
  printf 'echo util\n' > "$repo/shared-lib/util.sh"
  repo_abs="$(abspath "$repo")"

  run "$ANALYZE" "$repo" "$repo/skill-a"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}shared-lib${TAB}outside-subset${TAB}${repo_abs}/shared-lib/util.sh"
}

@test "classifies an escaping symlink as outside-subset when inside repo root, outside-repo when not" {
  repo="$BATS_TEST_TMPDIR/repo3"
  outside="$BATS_TEST_TMPDIR/not-in-repo3"
  mkdir -p "$repo/skill-a" "$repo/shared-lib" "$outside"
  printf '# skill-a\n' > "$repo/skill-a/SKILL.md"
  ln -s "../shared-lib" "$repo/skill-a/link-to-shared"
  ln -s "$outside" "$repo/skill-a/link-outside"
  repo_abs="$(abspath "$repo")"
  outside_abs="$(abspath "$outside")"

  run "$ANALYZE" "$repo" "$repo/skill-a"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}symlink${TAB}outside-subset${TAB}${repo_abs}/shared-lib"
  has_line "skill-a${TAB}symlink${TAB}outside-repo${TAB}${outside_abs}"
}

@test "reports external-deps.toml entries as external-dep / outside-repo" {
  repo="$BATS_TEST_TMPDIR/repo4"
  mkdir -p "$repo/skill-a"
  printf '%s\n' \
    '[[dependency]]' \
    'id = "example"' \
    'pattern = "example-external-service"' \
    > "$repo/external-deps.toml"
  printf '# skill-a\nTalks to example-external-service for lookups.\n' > "$repo/skill-a/SKILL.md"

  run "$ANALYZE" "$repo" "$repo/skill-a"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}external-dep${TAB}outside-repo${TAB}example-external-service"
}

@test "classifies a reference to the repo's shared scripts directory as ref-kind script" {
  repo="$BATS_TEST_TMPDIR/repo5"
  mkdir -p "$repo/skill-a" "$repo/scripts"
  printf '# skill-a\nRun scripts/tool.sh before committing.\n' > "$repo/skill-a/SKILL.md"
  printf 'echo tool\n' > "$repo/scripts/tool.sh"
  repo_abs="$(abspath "$repo")"

  run "$ANALYZE" "$repo" "$repo/skill-a"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}script${TAB}outside-subset${TAB}${repo_abs}/scripts/tool.sh"
}

@test "detects agent, persona, and command references within a selected skill" {
  repo="$BATS_TEST_TMPDIR/repo6"
  mkdir -p "$repo/skill-a/agents" "$repo/skill-a/personas" "$repo/skill-a/commands"
  printf '# skill-a\nDispatches agents/reviewer.md, loads personas/qa.persona, and defines commands/go.md.\n' \
    > "$repo/skill-a/SKILL.md"
  printf 'reviewer\n' > "$repo/skill-a/agents/reviewer.md"
  printf 'qa\n' > "$repo/skill-a/personas/qa.persona"
  printf 'go\n' > "$repo/skill-a/commands/go.md"
  repo_abs="$(abspath "$repo")"

  run "$ANALYZE" "$repo" "$repo/skill-a"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}agent${TAB}inside-subset${TAB}${repo_abs}/skill-a/agents/reviewer.md"
  has_line "skill-a${TAB}persona${TAB}inside-subset${TAB}${repo_abs}/skill-a/personas/qa.persona"
  has_line "skill-a${TAB}command${TAB}inside-subset${TAB}${repo_abs}/skill-a/commands/go.md"
}

@test "resolves a cross-skill agent reference against repo root, not the referencing skill's own dir" {
  # skill-a names skill-b's agents/x.md by its repo-root-relative path.
  # Resolving against SELF_ABS (skill-a) instead of REPO_ABS would produce
  # the wrong (nonexistent) target "<repo>/skill-a/skill-b/agents/x.md".
  repo="$BATS_TEST_TMPDIR/repo6b"
  mkdir -p "$repo/skill-a" "$repo/skill-b/agents"
  printf '# skill-a\nDelegates to skill-b/agents/x.md for review.\n' > "$repo/skill-a/SKILL.md"
  printf '# skill-b\n' > "$repo/skill-b/SKILL.md"
  printf 'reviewer\n' > "$repo/skill-b/agents/x.md"
  repo_abs="$(abspath "$repo")"

  run "$ANALYZE" "$repo" "$repo/skill-a" "$repo/skill-b"

  [ "$status" -eq 0 ]
  has_line "skill-a${TAB}agent${TAB}inside-subset${TAB}${repo_abs}/skill-b/agents/x.md"
}

@test "does not report a self-reference as a skill-ref" {
  repo="$BATS_TEST_TMPDIR/repo7"
  mkdir -p "$repo/skill-a"
  printf '# skill-a\nThe skill-a skill does X, Y, and Z.\n' > "$repo/skill-a/SKILL.md"

  run "$ANALYZE" "$repo" "$repo/skill-a"

  [ "$status" -eq 0 ]
  run bash -c "printf '%s\n' \"\$1\" | grep -F 'skill-a${TAB}skill-ref'" _ "$output"
  [ "$status" -ne 0 ]
}

@test "excludes node_modules and .git from the scan" {
  repo="$BATS_TEST_TMPDIR/repo8"
  mkdir -p "$repo/skill-a/node_modules/pkg" "$repo/skill-a/.git" "$repo/skill-b"
  printf '# skill-b\n' > "$repo/skill-b/SKILL.md"
  printf 'mentions skill-b here\n' > "$repo/skill-a/node_modules/pkg/index.js"
  printf 'mentions skill-b here\n' > "$repo/skill-a/.git/COMMIT_EDITMSG"
  printf '# skill-a\n' > "$repo/skill-a/SKILL.md"

  run "$ANALYZE" "$repo" "$repo/skill-a" "$repo/skill-b"

  [ "$status" -eq 0 ]
  ! printf '%s\n' "$output" | grep -qF "skill-ref"
}

@test "a selected skill dir with no regular files does not abort under bash 3.2 and still exits 0" {
  # Regression guard for the FILES[@] unbound-variable abort on bash <
  # 4.4: a selected skill directory with zero regular files (e.g. an
  # empty directory, or one containing only pruned subdirectories) yields
  # an empty FILES array. Expanding that unguarded under `set -u` in the
  # content-scan loop kills the whole script before it reaches its own
  # "always exits 0, report not a gate" contract. Forcing /bin/bash (bash
  # 3.2.57 on stock macOS) rather than whatever /usr/bin/env resolves to
  # is what catches that, same pattern as this file's own bash-3.2
  # forward-compat test above.
  [ -x /bin/bash ] || skip "no /bin/bash on this system"

  repo="$BATS_TEST_TMPDIR/repo10"
  mkdir -p "$repo/skill-empty"

  run /bin/bash "$ANALYZE" "$repo" "$repo/skill-empty"

  [ "$status" -eq 0 ]
  ! printf '%s\n' "$output" | grep -qi 'unbound variable'
}

@test "always exits 0, even with no arguments or a bogus repo root" {
  run "$ANALYZE"
  [ "$status" -eq 0 ]

  run "$ANALYZE" "$BATS_TEST_TMPDIR/does-not-exist" "$BATS_TEST_TMPDIR/does-not-exist/skill-a"
  [ "$status" -eq 0 ]
}
