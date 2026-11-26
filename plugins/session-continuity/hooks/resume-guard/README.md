# resume-guard

A SessionStart hook that warns (or blocks) when a RESUME prompt is loaded into an
already-warm session (≥250K `cache_read_input_tokens` on the first turn AND
`cache_creation` < 10K).

## What it does

Fires at session start. Reads the transcript for first-turn token counts and the
first user message. If the session looks warm (high cache_read, low cache_creation)
AND the first message contains a RESUME keyword, prints:

```
RESUME pattern detected: loading a resume prompt into a warm session
(312,000 cache_read, threshold 250,000). Open a fresh `claude` shell and paste
the RESUME prompt there — this session already has substantial prior context loaded.
Append [marathon-ok] to your message (or set MARATHON_OK=1) to bypass.
```

**RESUME keywords detected:** `RESUME-PROMPT.md`, `RESUME.md`, `claude-resume`,
`read the RESUME`.

**Bypass:** `[marathon-ok]` in the first message, or `MARATHON_OK=1` env var.

**Why the cache_creation guard:** A fresh session loading a large CLAUDE.md + 6
plugins generates ~50-80K cache_read on turn 1, not from prior conversation. The
creation guard (>10K creation = still warming up) prevents firing on fresh sessions.

## Installation

Registered automatically as a SessionStart hook via the plugin's `hooks.json`
when the `session-continuity` plugin is installed — no manual `settings.json`
edit needed.

To enable blocking mode (exit 2 — stops the session instead of only warning),
set `WARN_ONLY = False` in the script. Leave it in warn-only mode until you've
confirmed it fires accurately for your workflow.

## Uninstallation

Disable or remove the `session-continuity` plugin.
