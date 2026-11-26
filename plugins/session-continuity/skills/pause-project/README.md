# pause-project skill

Captures an in-flight project into three files (ROADMAP.md + RESUME-PROMPT.md +
docs/session-state.md) so it can be cleanly resumed in a fresh session later.

Invoked via the `Skill` tool with `skill: "pause-project"`, or triggered
automatically when the user signals they want to stop and come back later.

## Installation

The skill is available automatically once the `session-continuity` plugin is installed —
no symlink or manual step needed.

## What it produces

| File | Location | Purpose |
|------|----------|---------|
| `ROADMAP.md` | `docs/ROADMAP.md` | Durable project state; updated in-place across sessions |
| `RESUME-PROMPT.md` | project root | ≤150-word fresh-session prompt; paste into a new `claude` shell |
| `docs/session-state.md` | `docs/session-state.md` | Full context dump; read lazily by the resuming session |

## Key constraint

RESUME-PROMPT.md must be pasted into a **fresh** `claude` shell. The resume-guard
hook warns if it's loaded into a warm session (≥250K cache_read), because that
reloads context the session already holds.

## Compaction resistance

The skill is designed to survive context compaction mid-run. It uses a two-phase
write strategy:

1. **Phase 1 (safety net):** Write minimal stub files and commit immediately —
   before any summarization or analysis work. Even if compaction fires after
   this point, a valid (sparse) checkpoint exists on disk.
2. **Phase 2 (enrichment):** Skim the conversation, gather full context, and
   enrich the stub files with complete content. Commit again with the full
   checkpoint.

Both commits are **scoped** — they stage only the checkpoint files
(`RESUME-PROMPT.md`, `docs/session-state.md`, and in Phase 2 `docs/ROADMAP.md`
/ `RESUME-FLAGS.md`), never `git add -A` — so unrelated modified or untracked
files in the working tree are never swept into a checkpoint commit. The commit
is skipped entirely outside a git repo (the on-disk write is the real safety
net). The write-to-disk is what survives compaction; the commit adds
durability and a verifiable SHA.

The final message always includes the commit SHA (or notes the non-git case)
so the user can verify the checkpoint landed.

## See also

- `compact-to-file` — partitions a long, multi-topic session into
  `docs/context/<topic>.md` files and a manifest for lazy-loaded resume. Use it
  instead of this skill when the session covers 2+ distinct work threads.
