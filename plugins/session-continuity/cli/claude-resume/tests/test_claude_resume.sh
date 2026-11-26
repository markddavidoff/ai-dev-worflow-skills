#!/usr/bin/env bash
set -euo pipefail

PASS=0; FAIL=0

# Resolve the script under test relative to this test file, so tests pass
# regardless of whether the bin symlink is installed.
SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/claude-resume"

assert_eq() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        echo "PASS: $desc"; (( ++PASS ))
    else
        echo "FAIL: $desc"; echo "  expected: $expected"; echo "  actual:   $actual"; (( ++FAIL ))
    fi
}

# Source only the find_resume function from the script
# (we extract it to avoid running the main block during tests)
eval "$(grep -A 20 'find_resume()' "$SCRIPT" | sed '/^}$/q')"

# Test 1: finds RESUME-PROMPT.md in current directory
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
result=$(cd "$tmp" && find_resume)
assert_eq "finds file in cwd" "$tmp/RESUME-PROMPT.md" "$result"
rm -rf "$tmp"

# Test 2: finds RESUME-PROMPT.md in parent directory
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
mkdir -p "$tmp/a/b/c"
result=$(cd "$tmp/a/b/c" && find_resume)
assert_eq "finds file by walking up" "$tmp/RESUME-PROMPT.md" "$result"
rm -rf "$tmp"

# Test 3: exits 1 when no file found (must be run outside any project with RESUME-PROMPT.md)
tmp=$(mktemp -d)
mkdir -p "$tmp/nested"
actual_code=0
(cd "$tmp/nested" && find_resume) &>/dev/null || actual_code=$?
assert_eq "exits 1 when not found" "1" "$actual_code"
rm -rf "$tmp"

# Test 4: does not walk above HOME (create a temp dir that acts as HOME)
tmp=$(mktemp -d)
mkdir -p "$tmp/deep/project"
actual_code=0
(HOME="$tmp" && cd "$tmp/deep/project" && find_resume) &>/dev/null || actual_code=$?
assert_eq "stops at HOME" "1" "$actual_code"
rm -rf "$tmp"

# Test 5: finds RESUME-PROMPT.md at $HOME itself
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
mkdir -p "$tmp/nested"
result=$( (HOME="$tmp"; cd "$tmp/nested" && find_resume) )
assert_eq "finds file at HOME" "$tmp/RESUME-PROMPT.md" "$result"
rm -rf "$tmp"

# Extract parse_args for argument-splitting tests
eval "$(grep -A 60 'parse_args()' "$SCRIPT" | sed '/^}$/q')"

# Test 6: no args → no resume file, no claude args
parse_args
assert_eq "no args: empty resume file" "" "$RESUME_FILE"
assert_eq "no args: empty claude args" "" "${CLAUDE_ARGS[*]:-}"
assert_eq "no args: empty worktree name" "" "$WORKTREE_NAME"

# Test 7: flags only are forwarded to claude, resume file left empty
parse_args --resume abc-123
assert_eq "flags only: empty resume file" "" "$RESUME_FILE"
assert_eq "flags only: forwarded verbatim" "--resume abc-123" "${CLAUDE_ARGS[*]}"

# Test 8: leading non-flag arg is the resume file
parse_args /tmp/RESUME-PROMPT.md
assert_eq "positional: resume file set" "/tmp/RESUME-PROMPT.md" "$RESUME_FILE"
assert_eq "positional: no claude args" "" "${CLAUDE_ARGS[*]:-}"

# Test 9: resume file + trailing flags both captured
parse_args /tmp/RESUME-PROMPT.md --model opus
assert_eq "mixed: resume file set" "/tmp/RESUME-PROMPT.md" "$RESUME_FILE"
assert_eq "mixed: trailing flags forwarded" "--model opus" "${CLAUDE_ARGS[*]}"

# Test 10: --claude-suffix is consumed, not forwarded
parse_args --claude-suffix 2
assert_eq "suffix: captured" "2" "$CLAUDE_SUFFIX"
assert_eq "suffix: not forwarded" "" "${CLAUDE_ARGS[*]:-}"

# Test 11: --claude-suffix=N form
parse_args --claude-suffix=3
assert_eq "suffix=: captured" "3" "$CLAUDE_SUFFIX"

# Test 12: suffix coexists with forwarded flags and a resume file
parse_args /tmp/RESUME-PROMPT.md --claude-suffix 2 --resume abc-123
assert_eq "suffix mixed: resume file" "/tmp/RESUME-PROMPT.md" "$RESUME_FILE"
assert_eq "suffix mixed: suffix captured" "2" "$CLAUDE_SUFFIX"
assert_eq "suffix mixed: only --resume forwarded" "--resume abc-123" "${CLAUDE_ARGS[*]}"

# Test 13: --claude-suffix with no value errors (exit 1)
actual_code=0
parse_args --claude-suffix &>/dev/null || actual_code=$?
assert_eq "suffix: missing value errors" "1" "$actual_code"

# Test 14: --claude-prefix is an alias for --claude-suffix
parse_args --claude-prefix 2
assert_eq "prefix: captured as suffix" "2" "$CLAUDE_SUFFIX"
assert_eq "prefix: not forwarded" "" "${CLAUDE_ARGS[*]:-}"

# Test 15: --claude-prefix=N form
parse_args --claude-prefix=3
assert_eq "prefix=: captured" "3" "$CLAUDE_SUFFIX"

# Test 16: --claude-prefix with no value errors (exit 1)
actual_code=0
parse_args --claude-prefix &>/dev/null || actual_code=$?
assert_eq "prefix: missing value errors" "1" "$actual_code"

# Test 17: --worktree is consumed into WORKTREE_NAME and forwarded to CLAUDE_ARGS
parse_args --worktree fancy-squishing-thimble
assert_eq "worktree: name captured" "fancy-squishing-thimble" "$WORKTREE_NAME"
assert_eq "worktree: forwarded to claude" "--worktree fancy-squishing-thimble" "${CLAUDE_ARGS[*]}"

# Test 18: --worktree=NAME form
parse_args --worktree=my-feature
assert_eq "worktree=: name captured" "my-feature" "$WORKTREE_NAME"
assert_eq "worktree=: forwarded to claude" "--worktree=my-feature" "${CLAUDE_ARGS[*]}"

# Test 19: --worktree coexists with --claude-prefix and other flags
parse_args --claude-prefix 2 --worktree my-wt --resume abc-123
assert_eq "worktree mixed: suffix captured" "2" "$CLAUDE_SUFFIX"
assert_eq "worktree mixed: worktree name captured" "my-wt" "$WORKTREE_NAME"
assert_eq "worktree mixed: --worktree and --resume forwarded" "--worktree my-wt --resume abc-123" "${CLAUDE_ARGS[*]}"

# Test 20: --worktree with no value errors (exit 1)
actual_code=0
parse_args --worktree &>/dev/null || actual_code=$?
assert_eq "worktree: missing value errors" "1" "$actual_code"

# Test 21: REGRESSION — a plus-encoded worktree name is normalized to slashes in the
# value forwarded to claude. EnterWorktree writes the branch "feat/the-pass-spec" to
# disk as the directory basename "feat+the-pass-spec", and a user naturally types that
# on-disk form. claude rejects "+" as an invalid worktree-name character, so claude-resume
# must convert "+" → "/" before forwarding. WORKTREE_NAME (used only to LOCATE the resume
# file, and find_worktree_resume matches both forms) stays exactly as typed.
parse_args --worktree feat+the-pass-spec
assert_eq "worktree +: name captured as typed" "feat+the-pass-spec" "$WORKTREE_NAME"
assert_eq "worktree +: forwarded value normalized to slashes" "--worktree feat/the-pass-spec" "${CLAUDE_ARGS[*]}"

# Test 22: --worktree=NAME form also normalizes plus to slash in the forwarded value.
parse_args --worktree=feat+the-pass-spec
assert_eq "worktree=+: name captured as typed" "feat+the-pass-spec" "$WORKTREE_NAME"
assert_eq "worktree=+: forwarded value normalized to slashes" "--worktree=feat/the-pass-spec" "${CLAUDE_ARGS[*]}"

# --- find_worktree_resume tests (require a real git repo with worktrees) ---
# find_worktree_resume delegates to find_resumes_in_dir, so extract both.
eval "$(grep -A 20 'find_resumes_in_dir()' "$SCRIPT" | sed '/^}$/q')"
eval "$(grep -A 20 'find_worktree_resume()' "$SCRIPT" | sed '/^}$/q')"

# Set up a temporary git repo for worktree tests
wt_tmp=$(mktemp -d)
wt_tmp=$(cd "$wt_tmp" && pwd -P)  # resolve symlinks (macOS /var → /private/var)
git -C "$wt_tmp" init -q
git -C "$wt_tmp" config user.email "test@test.com"
git -C "$wt_tmp" config user.name "Test"
git -C "$wt_tmp" commit --allow-empty -m "init" -q

# Test 23: finds RESUME-PROMPT.md in named worktree
mkdir -p "$wt_tmp/wt"
git -C "$wt_tmp" worktree add "$wt_tmp/wt/myfeature" -b myfeature -q
touch "$wt_tmp/wt/myfeature/RESUME-PROMPT.md"
result=$(cd "$wt_tmp" && find_worktree_resume "myfeature")
assert_eq "wt resume: found in named worktree" "$wt_tmp/wt/myfeature/RESUME-PROMPT.md" "$result"

# Test 24: returns 1 for nonexistent worktree name
actual_code=0
(cd "$wt_tmp" && find_worktree_resume "nonexistent") &>/dev/null || actual_code=$?
assert_eq "wt resume: returns 1 for nonexistent" "1" "$actual_code"

# Test 25: returns 1 when worktree exists but has no RESUME-PROMPT.md
git -C "$wt_tmp" worktree add "$wt_tmp/wt/other" -b other -q
actual_code=0
(cd "$wt_tmp" && find_worktree_resume "other") &>/dev/null || actual_code=$?
assert_eq "wt resume: returns 1 when no resume file in worktree" "1" "$actual_code"

# Test 26: matches worktree by slash-to-plus normalized name
# EnterWorktree converts "fix/my-feature" → directory "fix+my-feature"
mkdir -p "$wt_tmp/wt/fix+my-feature"
git -C "$wt_tmp" worktree add "$wt_tmp/wt/fix+my-feature" -b fix-my-feature -q
touch "$wt_tmp/wt/fix+my-feature/RESUME-PROMPT.md"
result=$(cd "$wt_tmp" && find_worktree_resume "fix/my-feature")
assert_eq "wt resume: slash-to-plus normalization" "$wt_tmp/wt/fix+my-feature/RESUME-PROMPT.md" "$result"

# Test 26b: REGRESSION — a RESUME-PROMPT.md nested in a SUBDIRECTORY of the worktree
# is found. This is the reported failure: the project lived at
# experiments/local-review-harness/ inside a monorepo worktree, so the old
# root-only check ($wt_path/RESUME-PROMPT.md) missed it and --worktree silently
# failed to locate the prompt.
git -C "$wt_tmp" worktree add "$wt_tmp/wt/nested-proj" -b nested-proj -q
mkdir -p "$wt_tmp/wt/nested-proj/experiments/harness"
touch "$wt_tmp/wt/nested-proj/experiments/harness/RESUME-PROMPT.md"
result=$(cd "$wt_tmp" && find_worktree_resume "nested-proj")
assert_eq "wt resume: found nested in subdir" "$wt_tmp/wt/nested-proj/experiments/harness/RESUME-PROMPT.md" "$result"

rm -rf "$wt_tmp"

# --- load_resume_flags / merge_resume_flags tests ---
eval "$(sed -n '/^load_resume_flags()/,/^}/p' "$SCRIPT")"
eval "$(sed -n '/^flag_already_set()/,/^}/p' "$SCRIPT")"
eval "$(sed -n '/^merge_resume_flags()/,/^}/p' "$SCRIPT")"

# Test 27: loads flags from RESUME-FLAGS.md
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
--enable-auto-mode
--model claude-opus-4-8
EOF
load_resume_flags "$tmp/RESUME-PROMPT.md"
assert_eq "load flags: reads two flags" "--enable-auto-mode --model claude-opus-4-8" "${RESUME_FLAGS[*]}"
rm -rf "$tmp"

# Test 28: skips comments and blank lines
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
# Session flags
--enable-auto-mode

# Model setting
--model claude-opus-4-8
EOF
load_resume_flags "$tmp/RESUME-PROMPT.md"
assert_eq "load flags: skips comments/blanks" "--enable-auto-mode --model claude-opus-4-8" "${RESUME_FLAGS[*]}"
rm -rf "$tmp"

# Test 29: no RESUME-FLAGS.md → empty array
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
load_resume_flags "$tmp/RESUME-PROMPT.md"
assert_eq "load flags: no file → empty" "" "${RESUME_FLAGS[*]:-}"
rm -rf "$tmp"

# Test 30: merge_resume_flags prepends to CLAUDE_ARGS
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
--enable-auto-mode
--model claude-opus-4-8
EOF
parse_args --resume abc-123
load_resume_flags "$tmp/RESUME-PROMPT.md"
merge_resume_flags 2>/dev/null
assert_eq "merge flags: prepended" "--enable-auto-mode --model claude-opus-4-8 --resume abc-123" "${CLAUDE_ARGS[*]}"
rm -rf "$tmp"

# Test 31: user-supplied flag takes precedence (--model on CLI overrides file)
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
--enable-auto-mode
--model claude-opus-4-8
EOF
parse_args --model claude-sonnet-4-6
load_resume_flags "$tmp/RESUME-PROMPT.md"
merge_resume_flags 2>/dev/null
assert_eq "merge flags: CLI overrides file --model" "--enable-auto-mode --model claude-sonnet-4-6" "${CLAUDE_ARGS[*]}"
rm -rf "$tmp"

# Test 32: user-supplied boolean flag takes precedence
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
--enable-auto-mode
--model claude-opus-4-8
EOF
parse_args --enable-auto-mode --model claude-sonnet-4-6
load_resume_flags "$tmp/RESUME-PROMPT.md"
merge_resume_flags 2>/dev/null
assert_eq "merge flags: CLI has both → file skipped" "--enable-auto-mode --model claude-sonnet-4-6" "${CLAUDE_ARGS[*]}"
rm -rf "$tmp"

# Test 33: --remote-control boolean flag is loaded and merged
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
--enable-auto-mode
--model claude-opus-4-8
--remote-control
EOF
parse_args --resume abc-123
load_resume_flags "$tmp/RESUME-PROMPT.md"
merge_resume_flags 2>/dev/null
assert_eq "merge flags: --remote-control included" "--enable-auto-mode --model claude-opus-4-8 --remote-control --resume abc-123" "${CLAUDE_ARGS[*]}"
rm -rf "$tmp"

# Test 34: user-supplied --remote-control takes precedence (not duplicated)
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
--enable-auto-mode
--remote-control
EOF
parse_args --remote-control --resume abc-123
load_resume_flags "$tmp/RESUME-PROMPT.md"
merge_resume_flags 2>/dev/null
assert_eq "merge flags: CLI --remote-control wins" "--enable-auto-mode --remote-control --resume abc-123" "${CLAUDE_ARGS[*]}"
rm -rf "$tmp"

# Test 35: REGRESSION — merge with EMPTY CLAUDE_ARGS (no CLI args).
# This is the real-world failure: running `claude-resume` with no extra args
# leaves CLAUDE_ARGS empty, and a RESUME-FLAGS.md with a --flag drives
# merge_resume_flags → flag_already_set, whose `for arg in "${CLAUDE_ARGS[@]}"`
# raised "unbound variable" under bash < 4.4 (macOS 3.2) + set -u.
# Every other merge test pre-seeds CLAUDE_ARGS via `parse_args --resume abc-123`,
# so none exercised the empty path.
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
cat > "$tmp/RESUME-FLAGS.md" <<'EOF'
--model claude-opus-4-8
EOF
parse_args                       # no args → CLAUDE_ARGS is empty
load_resume_flags "$tmp/RESUME-PROMPT.md"
merge_code=0
merge_resume_flags 2>/dev/null || merge_code=$?
assert_eq "merge flags: empty CLAUDE_ARGS does not crash" "0" "$merge_code"
assert_eq "merge flags: empty CLAUDE_ARGS gets flags" "--model claude-opus-4-8" "${CLAUDE_ARGS[*]:-}"
rm -rf "$tmp"

# Test 36: REGRESSION — whitespace-only line in RESUME-FLAGS.md does not crash.
# A non-empty but all-whitespace line passes the `-z` blank guard yet yields no
# words; the empty `words` expansion must not raise "unbound variable".
tmp=$(mktemp -d)
touch "$tmp/RESUME-PROMPT.md"
printf '   \n--model claude-opus-4-8\n' > "$tmp/RESUME-FLAGS.md"
load_code=0
load_resume_flags "$tmp/RESUME-PROMPT.md" || load_code=$?
assert_eq "load flags: whitespace-only line does not crash" "0" "$load_code"
assert_eq "load flags: whitespace-only line skipped" "--model claude-opus-4-8" "${RESUME_FLAGS[*]:-}"
rm -rf "$tmp"

# --- find_resume_in_worktree tests: the nearest prompt wins over the all-worktree scan ---
# REGRESSION: with no explicit path and no --worktree, claude-resume scanned every
# worktree of the repo first and ignored the current directory, so in a repo with
# many resume prompts the picker always appeared — even from inside the project
# whose prompt you wanted. The prompt nearest the cwd (within the current
# worktree) must win; the all-worktree picker is only for when there is none.
eval "$(sed -n '/^find_resume_in_worktree()/,/^}/p' "$SCRIPT")"

nr_tmp=$(mktemp -d)
nr_tmp=$(cd "$nr_tmp" && pwd -P)  # resolve symlinks (macOS /var → /private/var)
nr_repo="$nr_tmp/repo"
mkdir -p "$nr_repo"
git -C "$nr_repo" init -q
git -C "$nr_repo" config user.email "test@test.com"
git -C "$nr_repo" config user.name "Test"
git -C "$nr_repo" commit --allow-empty -m "init" -q
mkdir -p "$nr_repo/amical-fork/src/deep" "$nr_repo/fork-watch" "$nr_repo/other"
touch "$nr_repo/amical-fork/RESUME-PROMPT.md" "$nr_repo/fork-watch/RESUME-PROMPT.md"

# Test 37: finds the prompt in the current directory inside a repo
result=$(cd "$nr_repo/amical-fork" && find_resume_in_worktree)
assert_eq "nearest: prompt in cwd" "$nr_repo/amical-fork/RESUME-PROMPT.md" "$result"

# Test 38: finds the prompt by walking up from a nested directory
result=$(cd "$nr_repo/amical-fork/src/deep" && find_resume_in_worktree)
assert_eq "nearest: walks up to the project prompt" "$nr_repo/amical-fork/RESUME-PROMPT.md" "$result"

# Test 39: does not pick a SIBLING project's prompt
actual_code=0
(cd "$nr_repo/other" && find_resume_in_worktree) &>/dev/null || actual_code=$?
assert_eq "nearest: ignores sibling prompts" "1" "$actual_code"

# Test 40: nearest wins over a farther ancestor; the farther one is used when nothing is nearer
touch "$nr_repo/RESUME-PROMPT.md"
result=$(cd "$nr_repo/amical-fork/src/deep" && find_resume_in_worktree)
assert_eq "nearest: nearer prompt beats repo-root prompt" "$nr_repo/amical-fork/RESUME-PROMPT.md" "$result"
result=$(cd "$nr_repo/other" && find_resume_in_worktree)
assert_eq "nearest: falls back to the repo-root prompt" "$nr_repo/RESUME-PROMPT.md" "$result"
rm -f "$nr_repo/RESUME-PROMPT.md"

# Test 41: never walks above the repo's top level
touch "$nr_tmp/RESUME-PROMPT.md"
actual_code=0
(cd "$nr_repo/other" && find_resume_in_worktree) &>/dev/null || actual_code=$?
assert_eq "nearest: stops at the repo top level" "1" "$actual_code"
rm -f "$nr_tmp/RESUME-PROMPT.md"

# Test 42: outside a git repo it returns 1 (the plain walk-up fallback handles that case)
nogit=$(mktemp -d)
nogit=$(cd "$nogit" && pwd -P)
touch "$nogit/RESUME-PROMPT.md"
actual_code=0
(cd "$nogit" && find_resume_in_worktree) &>/dev/null || actual_code=$?
assert_eq "nearest: returns 1 outside a git repo" "1" "$actual_code"
rm -rf "$nogit"

# Test 43: inside a linked worktree, only that worktree is searched
mkdir -p "$nr_tmp/wt"
git -C "$nr_repo" worktree add "$nr_tmp/wt/feat" -b feat -q
mkdir -p "$nr_tmp/wt/feat/proj"
touch "$nr_tmp/wt/feat/proj/RESUME-PROMPT.md"
result=$(cd "$nr_tmp/wt/feat/proj" && find_resume_in_worktree)
assert_eq "nearest: linked worktree project prompt" "$nr_tmp/wt/feat/proj/RESUME-PROMPT.md" "$result"
actual_code=0
(cd "$nr_tmp/wt/feat" && find_resume_in_worktree) &>/dev/null || actual_code=$?
assert_eq "nearest: linked worktree root does not borrow other trees' prompts" "1" "$actual_code"

# --- end-to-end through the real script (stub claude/pbcopy on PATH) ---
# fzf is deliberately left off PATH so the numbered menu (not fzf) appears.
nr_bin="$nr_tmp/bin"; mkdir -p "$nr_bin"
printf '#!/usr/bin/env bash\necho "CLAUDE_ARGS: $*"\n' > "$nr_bin/claude"
printf '#!/usr/bin/env bash\ncat >/dev/null\n' > "$nr_bin/pbcopy"
chmod +x "$nr_bin/claude" "$nr_bin/pbcopy"

# Test 44: from inside a project, the script uses ITS prompt and shows no picker
# stdin is a finite "q": if the picker wrongly appears it aborts instead of
# looping forever on EOF, so a regression FAILS this test rather than hanging it.
nr_a=$(cd "$nr_repo/amical-fork" && printf 'q\n' | PATH="$nr_bin:/usr/bin:/bin" bash "$SCRIPT" 2>&1) || true
if grep -qF "Resuming from: $nr_repo/amical-fork/RESUME-PROMPT.md" <<<"$nr_a" \
    && ! grep -qF "Multiple resume prompts" <<<"$nr_a"; then
    echo "PASS: e2e nearest: project prompt used, no picker"; (( ++PASS ))
else
    echo "FAIL: e2e nearest: project prompt used, no picker"; echo "  output: $nr_a"; (( ++FAIL ))
fi

# Test 45: from a directory with no prompt of its own, the picker still lists every worktree's prompts
nr_b=$(cd "$nr_repo/other" && printf '1\n' | PATH="$nr_bin:/usr/bin:/bin" bash "$SCRIPT" 2>&1) || true
if grep -qF "Multiple resume prompts found" <<<"$nr_b" && grep -qF "$nr_tmp/wt/feat/proj" <<<"$nr_b"; then
    echo "PASS: e2e no nearest prompt: picker lists other worktrees' prompts"; (( ++PASS ))
else
    echo "FAIL: e2e no nearest prompt: picker lists other worktrees' prompts"; echo "  output: $nr_b"; (( ++FAIL ))
fi
rm -rf "$nr_tmp"

# --- END-TO-END: the reported bug, driven through the real script ---
# Reproduces exactly what failed: a nested RESUME-PROMPT.md
# (experiments/harness/RESUME-PROMPT.md) inside a linked worktree, resolved via
# `claude-resume --worktree <name>`. Unit tests cover find_worktree_resume in
# isolation; this exercises the whole selection flow + arg forwarding by running
# the actual script with `claude` (and the clipboard tools) stubbed on PATH.
e2e_tmp=$(mktemp -d); e2e_tmp=$(cd "$e2e_tmp" && pwd -P)
git -C "$e2e_tmp" init -q
git -C "$e2e_tmp" config user.email "test@test.com"
git -C "$e2e_tmp" config user.name "Test"
git -C "$e2e_tmp" commit --allow-empty -m init -q
git -C "$e2e_tmp" worktree add "$e2e_tmp/wt/ci-reviewer-repro" -b ci-reviewer-repro -q
nested_prompt="$e2e_tmp/wt/ci-reviewer-repro/experiments/harness/RESUME-PROMPT.md"
mkdir -p "$(dirname "$nested_prompt")"
printf 'resume me\n' > "$nested_prompt"

# Stub `claude` (echoes its args instead of launching) plus pbcopy/xclip (so the
# clipboard step is a silent no-op and does not clobber the tester's clipboard).
stub_bin="$e2e_tmp/bin"; mkdir -p "$stub_bin"
printf '#!/usr/bin/env bash\necho "CLAUDE_ARGS: $*"\n' > "$stub_bin/claude"
printf '#!/usr/bin/env bash\ncat >/dev/null\n' > "$stub_bin/pbcopy"
cp "$stub_bin/pbcopy" "$stub_bin/xclip"
chmod +x "$stub_bin/claude" "$stub_bin/pbcopy" "$stub_bin/xclip"

# Case A: `claude-resume --worktree ci-reviewer-repro` from the repo root finds
# the NESTED prompt and forwards --worktree to claude. (The pre-fix bug: nothing
# found, no command worked.)
e2e_a=$(cd "$e2e_tmp" && PATH="$stub_bin:$PATH" bash "$SCRIPT" --worktree ci-reviewer-repro 2>&1) || true
if grep -qF "Resuming from: $nested_prompt" <<<"$e2e_a"; then
    echo "PASS: e2e --worktree: discovers nested RESUME-PROMPT.md"; (( ++PASS ))
else
    echo "FAIL: e2e --worktree: discovers nested RESUME-PROMPT.md"; echo "  output: $e2e_a"; (( ++FAIL ))
fi
if grep -qE "CLAUDE_ARGS:.*--worktree ci-reviewer-repro" <<<"$e2e_a"; then
    echo "PASS: e2e --worktree: forwarded to claude"; (( ++PASS ))
else
    echo "FAIL: e2e --worktree: forwarded to claude"; echo "  output: $e2e_a"; (( ++FAIL ))
fi

# Case B: the belt-and-suspenders explicit-path fallback the skill recommends —
# prompt path FIRST, then --worktree — resolves the given file and still forwards
# --worktree to claude.
e2e_b=$(cd "$e2e_tmp" && PATH="$stub_bin:$PATH" bash "$SCRIPT" "$nested_prompt" --worktree ci-reviewer-repro 2>&1) || true
if grep -qF "Resuming from: $nested_prompt" <<<"$e2e_b" && grep -qE "CLAUDE_ARGS:.*--worktree ci-reviewer-repro" <<<"$e2e_b"; then
    echo "PASS: e2e explicit-path + --worktree: file used, flag forwarded"; (( ++PASS ))
else
    echo "FAIL: e2e explicit-path + --worktree: file used, flag forwarded"; echo "  output: $e2e_b"; (( ++FAIL ))
fi
rm -rf "$e2e_tmp"

echo ""
echo "Results: $PASS passed, $FAIL failed"
[[ $FAIL -eq 0 ]]
