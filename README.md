# ai-development-skills

A [Claude Code plugin marketplace](https://docs.claude.com/en/docs/claude-code/plugin-marketplaces)
with one plugin, **session-continuity**: a toolkit for pausing a Claude Code session mid-task and
resuming it later — in a fresh session — without losing context.

## Quickstart

1. Add the marketplace and install the plugin:
   ```
   /plugin marketplace add markddavidoff/ai-development-skills
   ```
   then install `session-continuity` from the marketplace.
2. Run `/install-session-clis` to put the `claude-resume` and `paused-sessions` command-line
   tools on your `PATH` (symlinked into `~/.local/bin`).
3. That's it. The `resume-guard` hook registers itself automatically — no settings edit needed.

## What's inside

- **pause-project** (skill) — captures an in-flight project into `RESUME-PROMPT.md` and
  `docs/session-state.md` so a fresh session can resume cleanly.
- **compact-to-file** (skill) — splits a long, multi-topic session into per-topic files for
  lazy-loaded resume; extends `pause-project`.
- **claude-resume** (CLI) — resumes a paused project in a fresh Claude session by finding its
  `RESUME-PROMPT.md`, copying it, and launching `claude`.
- **paused-sessions** (CLI) — interactively discovers and resumes paused Claude sessions by
  scanning for `RESUME-PROMPT.md` files.
- **resume-guard** (hook) — a SessionStart hook that nudges you to resume in a fresh session
  instead of reloading a resume prompt into an already-warm one.

## License

Source-available, not OSI open-source. See [LICENSE](LICENSE).
