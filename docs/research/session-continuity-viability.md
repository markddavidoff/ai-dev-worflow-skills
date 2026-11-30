# Is session-continuity still needed?

**Verdict: the plugin's original cost argument is largely obsolete; its durable-handoff value is
real.** An independent review of `session-continuity` against late-2026 Claude Code capabilities
(native auto-compaction, microcompaction, Memory) found that the premise motivating the toolkit —
"a warm, growing session is expensive, so checkpoint and restart fresh" — has mostly inverted. The
plugin should not be sold as a cost-saver; it should be sold as a deliberate, durable checkpoint
that survives what a session can't.

## Per-component assessment

| Component | Still fills a real gap? | Why |
|---|---|---|
| `pause-project` (skill) | Yes, narrower than originally framed | Native auto-compact summarizes in place but is lossy and generic. A hand-authored `RESUME-PROMPT.md` + `docs/session-state.md` is higher-signal, and — unlike a session — survives multi-day gaps, machine reboots, and handoff to a teammate or a different account. Native Memory now covers part of this. The pitch should be *durable checkpoint/handoff*, not cost. |
| `compact-to-file` (skill) | Mostly redundant | Native **microcompaction** retroactively rewrites the high-volume tool results (file reads, bash, grep) that dominate a session's size; auto-compaction and subagents already give topic-scoped context relief in place. Lazy-load-by-topic is marginally distinct — see the follow-up note below — but rarely worth the ceremony for most sessions. |
| `claude-resume` (CLI) | Thin convenience wrapper | Its value is entirely contingent on the fresh-session thesis being true, and that thesis mostly isn't anymore (see below). |
| `paused-sessions` (CLI) | Redundant for the common case | Native `--resume` / `--continue` and session listing already index real sessions. The one real edge: discovering a paused project's on-disk artifact (`RESUME-PROMPT.md`) across projects, which native session listing doesn't do. |
| `resume-guard` (hook) | Weakest premise | It nudges the user to restart instead of continuing warm — but restarting forfeits the prompt cache, which is a well-understood cache-killer (see `context-cost-economics.md`). It still catches one real anti-pattern: pasting a large `RESUME-PROMPT.md` into an already-large warm session. Narrow, but not nothing. |

## Is "fresh beats warm on cost" still true?

Mostly no. Cache reads cost roughly 10% of input price (Opus 4.8: $0.50 vs. $5/MTok). A warm
session's growing `cache_read` is billed at that discounted rate; a fresh start re-pays full price
to reload the resume prompt and files, and discards the accumulated cache outright. Native
microcompaction now attacks the exact tool-result growth that originally drove the cost leak this
toolkit was built to address. So warm-with-compaction usually wins on cost; fresh wins mainly on
*context cleanliness* for a genuinely new topic, or when the cache has already expired and there's
nothing warm left to protect. The original cost measurements (a 2026-06-19 audit, cited in the
plugin's prior SKILL.md text) were real, but they captured marathon-session misuse of resume
prompts — not evidence that disciplined warm continuation is expensive. See
`context-cost-economics.md` for the mechanics and the actual decision model this review implies.

## A follow-up this review surfaced, not yet settled

`compact-to-file`'s premise — partition into topic files, lazy-load only what's relevant — asks a
different question than built-in compaction does: "what does the *next step* need?" rather than
"summarize everything." That targeted-refocus framing can shrink the resume prefix further than a
general summary does, at the cost of being a forward bet (a dropped thread is gone, where a summary
at least leaves a breadcrumb). Whether that's worth keeping as a distinct skill, or folds into how
`pause-project` is pitched, is an open question for the next pass — not resolved by this research.

## What changed as a direct result of this review

The plugin's skills (`pause-project`, `compact-to-file`) and hook (`resume-guard`) had their
SKILL.md/README text reframed away from cost-savings language and toward durable value — commit
`e0bc430` on the extraction branch. No functionality was removed; only the stated rationale changed.
This review is what justified that change, and is recorded here so the reasoning survives the
commit message.
