# claude-resume

Resume a paused project in a fresh Claude Code session with one command.

Finds the `RESUME-PROMPT.md` nearest the current directory (the paste-ready
prompt written by the `pause-project` skill), copies it to the clipboard, and
launches `claude`. Paste as your first message to pick up where you left off.

## Why

The `pause-project` skill writes a two-file checkpoint:

| File | Audience |
|------|----------|
| `RESUME-PROMPT.md` (project root) | Claude — the pure, paste-ready prompt |
| `docs/session-state.md` | Human + lazy Claude reads — the "what was done" dump |

`claude-resume` removes the copy-paste ceremony: no hunting for the file, no
deciding which part to paste. Run it from inside the project's own directory.

## Usage

```bash
claude-resume                      # nearest RESUME-PROMPT.md (cwd → worktree root; else a picker), copy, launch claude
claude-resume path/to/RESUME.md    # use an explicit prompt file instead of searching
```

### Forwarding flags to `claude`

Any argument starting with `-` (and its values) is passed through verbatim to
`claude`. This lets you combine the clipboard-copy convenience with native
Claude Code flags:

```bash
claude-resume --resume <uuid>           # copy RESUME-PROMPT.md, then: claude --resume <uuid>
claude-resume --model opus              # copy RESUME-PROMPT.md, then: claude --model opus
claude-resume path/to/RESUME.md --model opus   # explicit file + forwarded flag
```

The leading non-flag argument (if present) is still treated as the prompt-file
path; everything else is forwarded.

### Resuming a project inside a git worktree

With no explicit file and no `--worktree`, `claude-resume` picks the prompt in
this order:

1. **The nearest prompt wins.** It checks the current directory, then each parent
   up to the top of the current git worktree, and uses the first
   `RESUME-PROMPT.md` it finds. It never looks in sibling directories or above the
   repo. So `cd amical-fork && claude-resume` resumes the prompt in `amical-fork/`,
   even in a repo that holds many other resume prompts.
2. **Otherwise, a picker over every worktree.** When nothing on that path holds a
   prompt, it scans **every worktree of the repo** for `RESUME-PROMPT.md` files —
   at any depth, not just each worktree root — and, if more than one turns up,
   shows an interactive picker (fzf when available, a numbered menu otherwise). So
   a nested checkpoint like `experiments/local-review-harness/RESUME-PROMPT.md` is
   discovered even from a sibling directory.
3. **Outside a git repo,** it walks up from the current directory to `$HOME`.

To target one worktree directly, pass `--worktree <name>`:

```bash
claude-resume --worktree ci-reviewer-repro       # find the prompt in that worktree, launch claude in it
```

`--worktree` does two things: it scopes the `RESUME-PROMPT.md` search to the
worktree whose directory basename is `<name>` (searching subdirectories too), and
it is forwarded to `claude` so the resumed session runs **in that worktree**. If
the worktree holds several prompts, the picker appears. `<name>` matches the
on-disk basename; since `EnterWorktree` encodes a branch's slashes as `+` on disk
(`feat/x` → `feat+x`), both `--worktree feat/x` and `--worktree feat+x` resolve,
and the value forwarded to `claude` is always the slash form (`claude` rejects
`+`).

The `pause-project` skill prints the exact `claude-resume` command to run when it
checkpoints — including `--worktree <name>` when the checkpoint is inside a linked
worktree.

### Restoring session flags from `RESUME-FLAGS.md`

When `claude-resume` finds a `RESUME-FLAGS.md` alongside the resolved
`RESUME-PROMPT.md`, it reads the flags and prepends them to the `claude`
command. This preserves run mode and model across pause/resume cycles without
manual flag re-entry.

The file uses one flag (or flag + value) per line. Comments (`#`) and blank
lines are ignored:

```markdown
# Session flags for claude-resume
--enable-auto-mode
--model claude-opus-4-8
--remote-control
```

When flags are loaded, a notice is printed:

```
Restoring session flags: --enable-auto-mode --model claude-opus-4-8 --remote-control
```

**User-supplied flags on the command line take precedence** over file-based
flags. For example, if `RESUME-FLAGS.md` contains `--model claude-opus-4-8`
but you run `claude-resume --model claude-sonnet-4-6`, the CLI value wins.

#### Supported flags

| Setting | Flag | Notes |
|---------|------|-------|
| Auto mode | `--enable-auto-mode` | Boolean flag |
| Model | `--model <model-id>` | Takes a value argument |
| Remote control | `--remote-control` | Boolean flag; restores remote-control access for the session |

Any flag not listed here is still forwarded verbatim — `merge_resume_flags`
passes through unknown flags. To skip a file-based flag for one run, supply
it on the CLI (user-supplied flags take precedence) or edit `RESUME-FLAGS.md`.

> **Tip:** Users who want remote control on every session can set it globally
> via `/config` → "Enable Remote Control for all sessions" and skip
> per-session capture entirely.

**Notes on `--remote-control`:**

- **Requires Claude Code v2.1.51+.** Older versions reject `--remote-control`
  as an unknown argument, which would abort the resumed launch. If you resume on
  an older CLI, drop the flag from `RESUME-FLAGS.md`.
- **This starts a *new* Remote Control session, not a reconnect.** Claude Code
  only auto-reconnects the *recorded* remote session when you resume a specific
  conversation with `claude --resume`/`--continue`. `claude-resume` launches a
  fresh session that replays `RESUME-PROMPT.md`, so `--remote-control` re-enables
  remote control by opening a new session (a new entry in the session list at
  claude.ai/code) rather than restoring the previous one. That's the intended
  behavior here; it just isn't the same session.

### Choosing a profile binary

`--claude-suffix <N>` is consumed by `claude-resume` itself (not forwarded) and
selects which binary to launch — `claude<N>` instead of `claude`. This pairs
with the per-profile shims (`claude2`, `claude3`, …) that `claude-profile`
installs:

```bash
claude-resume --claude-suffix 2                 # copy prompt, then: claude2
claude-resume --claude-suffix=2 --resume <uuid> # copy prompt, then: claude2 --resume <uuid>
```

Both `--claude-suffix 2` and `--claude-suffix=2` forms work. If the resulting
binary isn't on `$PATH`, the script errors and points you at
`claude-profile/setup/add-profile.sh`.

If **no** `RESUME-PROMPT.md` is found but pass-through flags were supplied, the
script warns and launches `claude <flags>` anyway — so `claude-resume --resume
<uuid>` works from any directory. With no flags and no prompt file found, it
exits with an error.

## Install

The easiest path is the `session-continuity` plugin's `/install-session-clis`
command, which runs this installer for you.

To install manually: the script lives in this repo and is symlinked into `~/.local/bin/`:

```bash
./install.sh      # symlink ~/.local/bin/claude-resume → this repo's script (idempotent)
./uninstall.sh    # remove the symlink (only if it points at this repo)
```

`install.sh` derives the source path from its own location, so the repo can be
moved — just re-run it. It warns if `~/.local/bin` isn't on your `$PATH`.

After installing, open a new shell (or run `hash -r`) and verify:

```bash
which claude-resume     # → ~/.local/bin/claude-resume (symlink into this repo)
```

## Requirements

- `claude` — Claude Code CLI, on `$PATH`
- Clipboard tool: `pbcopy` (macOS, built in) or `xclip` (Linux). Without one,
  the prompt is printed to stderr to copy manually.

## Tests

```bash
bash tests/test_claude_resume.sh
```

Covers `find_resume` (directory walk, `$HOME` boundary), `find_resume_in_worktree`
(nearest prompt within the current worktree, no sibling or above-repo matches, plus
end-to-end runs of the script showing the project's own prompt wins and the picker
still appears when none is nearby), `find_worktree_resume`
(named-worktree lookup, slash/plus normalization, nested-subdirectory discovery),
`parse_args` (prompt-file vs. forwarded-flag splitting), and the
`load_resume_flags`/`merge_resume_flags` pair. Tests run against the repo copy of
the script directly, independent of install state.

## See also

- `pause-project/` skill — writes `RESUME-PROMPT.md` + `docs/session-state.md`.
- Design + plan: `docs/superpowers/specs/`, `docs/superpowers/plans/`.
