# paused-sessions

Interactive CLI to discover and resume paused Claude sessions under the current
directory.

Scans (on every launch) for `RESUME-PROMPT.md` files — the artifact the
`pause-project` skill writes — including nested git repos and in-repo worktrees
(`<repo>/.claude/worktrees/<name>/`). Lists them most-recently-paused first,
previews each one's resume context, and lets you act.

## Usage

```bash
paused-sessions            # interactive selector (arrow keys + `/` to search)
paused-sessions --list     # plain sorted list (age, label, path)
paused-sessions --json     # machine-readable
```

### Keys

| Key | Action |
|-----|--------|
| `↑`/`↓` (or `j`/`k`) | Move the highlight |
| `PgUp`/`PgDn`, `g`/`G` | Page up/down · jump to top/bottom |
| `/` | Incremental search — type to filter; `Esc` cancels, `Enter` resumes the highlighted match |
| `Enter` | Resume: `cd` into the session dir and run `claude-resume` |
| `y` | Copy the session path to the clipboard |
| `o` | Reveal the session dir in the OS file browser |
| `q` / `Esc` / `Ctrl-C` | Quit |

The right-hand preview pane shows label, path, paused-age, the two session
indicators below (`disk` + `cache`), ROADMAP status, resume point, open
question, and restored flags for the highlighted session.

### Session indicators

Two independent badges tell you about the underlying Claude Code session
(read-only — nothing is written to `~/.claude`):

| Badge | Meaning |
|-------|---------|
| `●` (grey) | **Transcript on disk.** A session transcript exists under `~/.claude/projects/<encoded-cwd>/`, so this project can be natively resumed with full context (`claude --continue`/`--resume`) rather than only re-primed from `RESUME-PROMPT.md`. |
| `◉` (green) | **Likely in the API prompt cache.** The transcript was written within the prompt-cache TTL (5 min by default), so resuming now is likely to hit a warm cache. Purely time-based — a heuristic, not a guarantee. |

The preview spells both out: `disk` reports the session count + last-active age,
and `cache` reports `warm`/`cold`/`unknown` with the age. (Anthropic also offers
a 1-hour extended cache; change `_CACHE_TTL_SECONDS` if you rely on it.)

### Appearance

A BIOS-inspired theme rendered with Python's stdlib `curses` (no external
dependencies): a navy/cyan palette with three text tiers, a cyan selection bar, a
footer legend, and the color-coded right-side preview. Git-worktree sessions are
marked with a `⎇` glyph and shown as `repo › worktree`; the footer carries a
`⎇ worktree` legend.

Set `NO_COLOR=1` to render monochrome — the `⎇` glyph and column layout keep
worktree/type information legible without color. `--list` and `--json` are always
plain for scripting (and `paused-sessions` prints the plain list when its output
is piped instead of shown on a terminal).

## Scan roots

Defaults to the current directory. Override with repeated `--root` flags or the
`PAUSED_SESSIONS_ROOTS` env var (colon-separated). Precedence:
`--root` > `PAUSED_SESSIONS_ROOTS` > current directory.

Heavy/irrelevant directories (`node_modules`, `.git`, `venv`, `dist`, …) are
pruned; `.claude` is intentionally kept so in-repo worktrees are found.

## Install

```bash
./install.sh      # symlink ~/.local/bin/paused-sessions -> paused_sessions.py (idempotent)
./uninstall.sh    # remove the symlink (only if it points here)
```

## Requirements

- Python 3.8+ (stdlib only — the interactive selector uses `curses`).
- A terminal (TTY) for the interactive selector; when piped, the plain list is
  printed instead. `--list`/`--json` work anywhere.
- `claude-resume` on `$PATH` for the resume action.
- Clipboard via `pbcopy`/`xclip`; reveal via `open`/`xdg-open` (optional).

## Tests

```bash
cd paused-sessions && pytest -v
```

Fixtures are produced by a shared factory (`tests/conftest.py`) whose templates
mirror the real `pause-project` output shape, so a producer format change that
this consumer relies on breaks a test.

## See also

- `pause-project/` — writes `RESUME-PROMPT.md` (the signal this tool scans for).
- `claude-resume/` — the launcher the resume action delegates to.
