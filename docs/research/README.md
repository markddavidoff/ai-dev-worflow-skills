# Research: context, caching, and whether session-continuity still earns its keep

This directory tracks a research pass triggered by one question: does the `session-continuity`
plugin's original cost argument still hold, given how Claude's context management has moved since
early 2026? It's research, not a decision — the plugin ships unchanged (its SKILL.md text was
already reframed away from cost claims, in `e0bc430`, as a direct result of this research). What to
do with the findings — reframe further, add new tooling, retire a component — is a separate pass.

## Findings, in order

1. **[session-continuity-viability.md](session-continuity-viability.md)** — an independent review of
   whether each of the five plugin components still fills a real gap, given native auto-compaction,
   microcompaction, and Memory. Verdict: the plugin's original *cost* argument is now mostly backwards;
   its *durable checkpoint/handoff* value is real and should be the pitch instead.
2. **[context-cost-economics.md](context-cost-economics.md)** — how prompt caching actually prices a
   growing session, why restarting a warm session usually costs more than continuing it, and a decision
   model for when "just continue," "let built-in compaction run," or "refresh into a new session" each
   wins. The deciding variable is the size of the *stable base* (system + CLAUDE.md + tools + loaded
   files) a restart would have to cold-rewrite.
3. **[claude-code-base-optimization.md](claude-code-base-optimization.md)** — concrete, current-build
   levers for keeping that stable base small: skill-index deferral, MCP tool-schema deferral (mostly
   automatic already), and CLAUDE.md scoping. This is the practical follow-up to #2: shrinking the base
   shifts the inflection point toward "just continue" and away from needing to restart at all.

## Artifacts

[`artifacts/context-cost-curves.html`](artifacts/context-cost-curves.html) — the interactive chart
built from this research: context-size and cumulative-cost curves across five scenarios (no cache,
warm, restart, built-in compaction, refocus), plus an interactive inflection-point tool with sliders
for base size, conversation size, and cache state. Open it directly in a browser; it has no
dependencies. A live copy is also published as a Claude Artifact (link in the PR description) —
the checked-in file is the durable copy.

## Scope

This is a research-only branch: docs and a static artifact, no changes to the plugin's skills, CLIs,
or hook. Nothing here is merged or acted on by itself.
