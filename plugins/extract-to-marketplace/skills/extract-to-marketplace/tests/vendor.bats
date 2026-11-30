#!/usr/bin/env bats
# extract-to-marketplace/tests/vendor.bats
#
# TDD tests for vendor.sh, the vendoring step. Every fixture is a throwaway
# monorepo built fresh under $BATS_TEST_TMPDIR with neutral placeholder names
# (skill-a, shared-lib) — nothing here ever touches this repo itself.
#
# Precondition modeled by every fixture: <staging-dir> already holds a direct
# copy of the selected skill directories (same top-level names as under
# <repo-root>), including any symlink inside them preserved verbatim — the
# shape a plain `cp -r` of the subset would produce before vendoring runs.
# vendor.sh's job is to make that bundle self-contained.
#
# Output contract under test:
#   VENDORED\t<target>\t<dest>   per vendored dependency
#   UNMET\t<target>              per unapproved outside dependency still referenced
# Exit 0 only when every outside dependency is approved-and-vendored.

VENDOR="$BATS_TEST_DIRNAME/../scripts/vendor.sh"
TAB=$'\t'

abspath() { ( cd "$1" && pwd ); }

has_line() {
  printf '%s\n' "$output" | grep -F -q -x -- "$1"
}

@test "vendors an approved shared lib into the staging bundle and the copy is a real file, not a symlink" {
  repo="$BATS_TEST_TMPDIR/repo1"
  staging="$BATS_TEST_TMPDIR/staging1"
  mkdir -p "$repo/skill-a" "$repo/shared-lib" "$staging/skill-a"

  printf '# skill-a\n' > "$repo/skill-a/SKILL.md"
  printf 'echo util\n' > "$repo/shared-lib/util.sh"
  ln -s "../shared-lib" "$repo/skill-a/link-to-shared"

  # staging already holds a direct copy of skill-a, including the symlink,
  # dangling until vendor.sh materializes shared-lib into the bundle.
  cp "$repo/skill-a/SKILL.md" "$staging/skill-a/SKILL.md"
  ln -s "../shared-lib" "$staging/skill-a/link-to-shared"

  repo_abs="$(abspath "$repo")"
  staging_abs="$(abspath "$staging")"

  approved="$BATS_TEST_TMPDIR/approved1.txt"
  printf '%s\n' "$repo_abs/shared-lib" > "$approved"

  run "$VENDOR" "$repo" "$staging" "$approved"

  [ "$status" -eq 0 ]
  has_line "VENDORED${TAB}${repo_abs}/shared-lib${TAB}${staging_abs}/shared-lib"

  # The sibling vendored copy is real.
  [ -f "$staging_abs/shared-lib/util.sh" ]
  [ ! -L "$staging_abs/shared-lib/util.sh" ]

  # The former symlink inside the staged skill is also a real copy now,
  # never a dangling/absolute symlink (Review-Focus).
  [ ! -L "$staging_abs/skill-a/link-to-shared" ]
  [ -d "$staging_abs/skill-a/link-to-shared" ]
  [ -f "$staging_abs/skill-a/link-to-shared/util.sh" ]
  [ ! -L "$staging_abs/skill-a/link-to-shared/util.sh" ]
}

@test "reports UNMET and exits non-zero for a dependency left unapproved" {
  repo="$BATS_TEST_TMPDIR/repo2"
  staging="$BATS_TEST_TMPDIR/staging2"
  mkdir -p "$repo/skill-a" "$repo/shared-lib" "$staging/skill-a"

  printf '# skill-a\n' > "$repo/skill-a/SKILL.md"
  printf 'echo util\n' > "$repo/shared-lib/util.sh"
  ln -s "../shared-lib" "$repo/skill-a/link-to-shared"

  cp "$repo/skill-a/SKILL.md" "$staging/skill-a/SKILL.md"
  ln -s "../shared-lib" "$staging/skill-a/link-to-shared"

  repo_abs="$(abspath "$repo")"
  staging_abs="$(abspath "$staging")"

  # Nothing approved.
  approved="$BATS_TEST_TMPDIR/approved2.txt"
  printf '# no approvals\n' > "$approved"

  run "$VENDOR" "$repo" "$staging" "$approved"

  [ "$status" -ne 0 ]
  has_line "UNMET${TAB}${repo_abs}/shared-lib"

  # Declined dependency must never be silently shipped.
  [ ! -e "$staging_abs/shared-lib" ]
  [ -L "$staging_abs/skill-a/link-to-shared" ]
  ! printf '%s\n' "$output" | grep -qF "VENDORED"
}

@test "an empty subset (staging dir with no skill subdirs) does not abort under bash 3.2 and exits 0" {
  # Regression guard for the SUBSET_NAMES[@] unbound-variable abort on
  # bash < 4.4: vendor.sh infers its subset from staging-dir's own
  # top-level directories, so a staging dir with none yields an empty
  # SUBSET_NAMES array. Expanding that unguarded under `set -u` (two call
  # sites: building ORIGINAL_SKILL_ABS, and the per-skill symlink-rewrite
  # loop) kills the whole script before it reaches its own output
  # contract, instead of the correct "nothing selected, nothing to vendor,
  # nothing unmet" result. Forcing /bin/bash (bash 3.2.57 on stock macOS)
  # rather than whatever /usr/bin/env resolves to is what catches that,
  # same pattern as analyze-deps.bats's own bash-3.2 forward-compat test.
  [ -x /bin/bash ] || skip "no /bin/bash on this system"

  repo="$BATS_TEST_TMPDIR/repo-empty"
  staging="$BATS_TEST_TMPDIR/staging-empty"
  mkdir -p "$repo" "$staging"

  approved="$BATS_TEST_TMPDIR/approved-empty.txt"
  printf '# nothing selected, nothing to approve\n' > "$approved"

  run /bin/bash "$VENDOR" "$repo" "$staging" "$approved"

  [ "$status" -eq 0 ]
  ! printf '%s\n' "$output" | grep -qi 'unbound variable'
}

@test "a fully-approved subset vendors clean and exits 0" {
  repo="$BATS_TEST_TMPDIR/repo3"
  staging="$BATS_TEST_TMPDIR/staging3"
  mkdir -p "$repo/skill-a" "$repo/shared-lib" "$staging/skill-a"

  printf '# skill-a\nsource shared-lib/util.sh\n' > "$repo/skill-a/tool.sh"
  printf 'echo util\n' > "$repo/shared-lib/util.sh"

  cp "$repo/skill-a/tool.sh" "$staging/skill-a/tool.sh"

  repo_abs="$(abspath "$repo")"
  staging_abs="$(abspath "$staging")"

  approved="$BATS_TEST_TMPDIR/approved3.txt"
  printf '%s\n' "$repo_abs/shared-lib/util.sh" > "$approved"

  run "$VENDOR" "$repo" "$staging" "$approved"

  [ "$status" -eq 0 ]
  has_line "VENDORED${TAB}${repo_abs}/shared-lib/util.sh${TAB}${staging_abs}/shared-lib/util.sh"
  [ -f "$staging_abs/shared-lib/util.sh" ]
  [ ! -L "$staging_abs/shared-lib/util.sh" ]
  ! printf '%s\n' "$output" | grep -qF "UNMET"
}
