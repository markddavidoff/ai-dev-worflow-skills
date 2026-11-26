---
name: compact-to-file
description: Partition a long, multi-topic Claude Code session into topic-partitioned context files (manifest + per-topic + cross-topic-deps) so a fresh session resumes by lazy-loading only the relevant topic instead of re-reading one giant session-state.md. Use when pausing/checkpointing a session that has covered 2+ distinct work threads and is large (≥10K tokens / ≥40K chars). Extends pause-project. Trigger on "pause this", "checkpoint", "save state", "compact to files", or whenever pause-project runs on a long multi-thread session.
---

# compact-to-file

## Why this exists

`/compact` is lossy by design — it keeps what the model judges important *at
compaction time*, so for a multi-thread session it drops detail from inactive
threads. `pause-project` writes a single `session-state.md`, which for a long
multi-topic session is either too big (loads everything on resume → context
bloat) or too sparse (summary only → detail lost).

This skill partitions the session into **topic files with lazy loading**: resume
loads a tiny always-on `manifest.md` (the index) plus only the topic file(s)
relevant to the task at hand. A realistic resume loads roughly ~18% of the full
session size — a small, focused slice instead of re-reading the whole
transcript.

## When to use

- Pausing/checkpointing a session that has covered **2+ distinct work threads**.
- The session is **≥10K tokens / ≥40K chars** (below that, structured output
  approaches input size — partitioning doesn't pay off; just use plain
  `session-state.md`).
- As the partitioning step inside `pause-project` (see "Relationship" below).

## When NOT to use

- Single-topic sessions — one `session-state.md` is simpler.
- Sessions under ~10K tokens — the overhead isn't worth it.
- Mid-session continuation within the 5-min cache TTL — this is for cross-session
  pause/resume, not warm continuation.

## Procedure (partition)

Write all files into `docs/context/`. Produce:

1. **One `<topic-slug>.md` per work thread.** Each MUST have exactly these five
   sections (use these headings verbatim):
   - `## Status` — ≤1 line of current state only
   - `## Files in play` — file paths touched in this thread
   - `## Locked decisions` — decisions + their rationale
   - `## Open questions` — unresolved items (the blocker detail lives here)
   - `## Next step` — the concrete next action (dates/timeline live here)

2. **`cross-topic-deps.md`** — facts that span ≥2 topics: shared config, ordering
   constraints, inter-thread contracts, merge-order dependencies. This is the
   *only* correct home for cross-thread facts. No size cap.

3. **`manifest.md`** — the always-loaded index: a compact table of each topic slug
   + 1-line summary + 1-line dependency hints, plus an "Always load:
   cross-topic-deps.md" note. Keep it minimal — it's the only file loaded by
   default on resume.

### Extraction rules

- A fact belonging to exactly ONE thread appears in that thread's file ONLY —
  never duplicated verbatim into another topic file. Shared facts go in
  `cross-topic-deps.md`.
- Distribute interleaved/chronological content (work logs, daily notes) to the
  correct topic **by meaning**, not by surface headers. Do not dump a mixed log
  into one file; do not drop it.

### Conciseness directive (load-bearing — keeps the resume small and focused)

**These files are read ONLY by an LLM resuming the work — never by a human.**
Optimize for information density:

- Terse and dense. Telegraphic fragments, not full sentences. No narrative, no
  connective prose ("we then decided that…" → "decided:"), no restating the
  section heading, no hedging, no preamble.
- Lists and compact tables over paragraphs. Abbreviate where unambiguous.
- **Compress wording, not information.** Every load-bearing detail must survive:
  exact file paths, decisions AND rationale, numbers/thresholds/dates, open
  questions, next steps, cross-thread contracts. Dropping a needed detail is a
  failure; spending tokens on prose is also a failure.
- Litmus per line: "If I delete this, does a resuming LLM lose a fact it needs to
  act correctly?" No → cut. Yes → keep, densely.
- No padding. Empty `## Open questions` → "none".
- **State each fact exactly ONCE, in its single most-relevant section.** No
  cross-section repetition within a file. `## Status` names the state only — do
  NOT re-list blockers, progress counts, or dates that belong in Open questions /
  Next step.
- **Pointer, not restate, for cross-topic facts.** If a fact lives in
  `cross-topic-deps.md`, reference it ("see cross-topic-deps: <name>") instead of
  duplicating it into a topic file.

## On resume

- `manifest.md` loads as part of RESUME-PROMPT.md (small — just the index).
- Read the manifest, identify the topic(s) relevant to the current task, and
  proactively `Read` those topic file(s).
- Load `cross-topic-deps.md` whenever **two or more** topics are loaded.
- Do NOT auto-load every topic file — that defeats the purpose.

## Relationship to pause-project

This skill is the context-partitioning step of `pause-project`:
- `pause-project` gains a step: partition content → write `docs/context/` files.
- `RESUME-PROMPT.md` points at `manifest.md` (not at every topic file).
- `docs/session-state.md` is retained for backward compatibility, but for long
  multi-thread sessions the `docs/context/` files are the authoritative resume
  context.

## Output contract

```
docs/context/
  manifest.md            ← always loaded on resume; topic index, minimal
  <topic-slug>.md        ← one per thread; 5 required sections; loaded on demand
  cross-topic-deps.md    ← cross-thread facts; loaded when ≥2 topics active; uncapped
```

A correct partition: each topic file has all 5 sections; no single-thread fact
appears in two topic files; interleaved content is distributed by meaning; total
output stays well under ~45% of session size (so the resume stays small and focused).
