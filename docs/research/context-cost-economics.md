# Context, caching, and the continue/compact/refresh decision

**Figures below use illustrative Opus 4.8 rates** (input $5/MTok, cache read $0.50/MTok, cache
write $6.25/MTok for a 5-minute TTL) to make the mechanics concrete. The *shapes* of the arguments
hold across models; the exact numbers don't.

## The one fact everything else follows from

Prompt caching is a prefix match. In a growing conversation, each turn re-reads the entire prior
prefix as a cache hit and writes only the new delta. A response's `usage` object shows the split
directly:

- `cache_read_input_tokens` — the whole accumulated prefix, billed at the discounted read rate
  (~0.1× input). Grows every turn.
- `cache_creation_input_tokens` — the last turn's new content, billed at the write *premium*
  (1.25× input for the 5-minute TTL, 2× for the 1-hour TTL). Small, relative to the conversation.
- `input_tokens` — the uncached tail after the last breakpoint.

These three sum to the full prompt size. So in a warm, healthy loop, a 480K-token session reads
~all 480K at the cheap rate on every turn and writes only the newest delta. The bloat tax is real —
reading 480K at $0.50/MTok is still ~$0.24 *per turn*, forever, and it grows — but it is not full
price. That distinction is the whole argument this document makes.

## Why restarting usually costs more than continuing

A cache entry's TTL resets on every read, for free. Go idle longer than the TTL and the entry
expires; your next request has to rebuild the whole prefix at the *write* premium, not the read
discount. Restarting a session does the same thing deliberately, immediately: it throws away a
cache you've already paid to build, and the fresh session's first turn has to cold-write
(reload) whatever context it needs — at the premium rate, not the discount.

So "restart fresh to save money" only works out when there's genuinely nothing warm to protect —
i.e. the cache has already expired from a long gap. While a session is active and warm, the cheaper
move is almost always to **shrink the existing prefix in place** (compaction) rather than discard it
and cold-rewrite a new one (restart). This is the mechanical reason native microcompaction and
context-editing now outcompete a restart-based workflow for most sessions — see
`session-continuity-viability.md` for what that means for this plugin specifically.

## Cache keep-alive: what it is, who owns it

A related but distinct mechanism, included here because it kept coming up and is often conflated
with compaction: **cache keep-alive** is sending a cheap `max_tokens: 0` request against a cached
prefix shortly before its TTL expires, purely to refresh the timer. It's a *preserve* operation
(stop a cache from dying), not a *compact* operation (shrink what's in it) — the two are unrelated
despite both being "do something before the cache expires."

Ownership is layered:

- **Anthropic** owns the mechanism itself — TTL values, prefix-match semantics, read/write pricing.
  Nothing a client does changes these.
- **Whoever assembles the API requests** owns the *decision* to keep a cache alive — it's a request
  pattern, not a toggle. A hand-rolled API client has to implement it explicitly; an agent harness
  that owns request assembly can do it transparently.
- **In this harness (Claude Code), the harness owns it.** Session guidance here explicitly runs a
  1-hour cache TTL and tells the assistant *not* to schedule wakeups just to keep the cache warm —
  the harness has already decided keep-alive isn't something a skill or hook should hand-roll.

Practical implication for this plugin: cache keep-alive lives below the layer a skill or CLI can
reach. It is not a gap `session-continuity` should try to fill.

## The three-way decision: continue, built-in compaction, or refresh

At a decision point — context has grown large, the user is choosing what to do next — there are
three real options, and the deciding variable is **how large the stable base is**: the system
prompt, CLAUDE.md, tool schemas, and loaded files that a restart would have to cold-rewrite from
scratch.

| Option | What it costs | Wins when |
|---|---|---|
| **Continue cached** | Nothing upfront; the per-turn read tax keeps growing | The horizon is short — not enough future turns to earn back any upfront shrink cost |
| **Built-in compaction** | A cheap in-place read-and-summarize pass, keeping the stable base warm | Warm session, real bloat, a large stable base — compaction shrinks the bloat without forfeiting the expensive-to-rebuild base |
| **Refresh into a new session** | A full cold-rewrite of the stable base, plus a small curated resume | The stable base is small (little to re-establish), or the cache has already expired (nothing warm to protect either way) — refresh's much smaller resulting prefix wins the long game, plus it buys durable cross-session/cross-machine handoff for free |

This is the finding that should drive how `session-continuity` is pitched: it is not "cheaper than
doing nothing," it is "the right move when your base is small, or your cache is already cold, or
you need handoff that outlives one session." All three are real conditions; none of them is "always."

## Can the cache follow you into a new session?

Not directly — a cache entry is keyed to exact prefix bytes, the model, and the workspace, and it
only lives for its TTL. "Repointing" the cache really means getting the new session to rebuild a
prefix the old one already cached, so its first turn reads instead of cold-writes:

1. **Emit a deterministic, stable-ordered resume prefix.** If the resume artifact reconstructs
   system + instructions + the same initial files in the same byte order the old session cached,
   and it's within TTL, the new session's first request reads that entry instead of rewriting it.
2. **Pre-warm on resume.** A `max_tokens: 0` request against the resume prefix as the new session
   opens prefills the cache for a cheap read, so the first real turn lands warm.
3. **Keep re-included content byte-identical.** When a lazy-loaded file is pulled back in, including
   it verbatim (not re-serialized, not re-ordered) lets it reuse the cached block instead of writing
   a new one.

Honest limits: this only works within the TTL and only on an exact prefix match — a small, curated
resume prompt is a new prefix anyway and cheap to write, so repointing only pays when a session
would otherwise reload *large* shared context. And inside Claude Code specifically, the harness —
not a skill — owns the prefix and the cache; a skill's only lever is keeping what it emits
deterministic and stable-ordered so the harness *can* reuse it.

## Supporting artifact

[`artifacts/context-cost-curves.html`](artifacts/context-cost-curves.html) renders all of the above
as interactive charts: context-size and cumulative-cost curves across five scenarios, plus a sliders
tool that lets you drag base size, conversation size, and cache state and watch the continue /
compact / refresh crossover move.
