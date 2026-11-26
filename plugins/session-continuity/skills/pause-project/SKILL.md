---
name: pause-project
description: Capture an in-flight project into a ROADMAP.md + RESUME-PROMPT.md + docs/session-state.md set so it can be cleanly resumed in a fresh session later. Use whenever the user says they want to pause, stop for now, come back to this later, set this aside, shelve this, park this, take a break from this, save state, snapshot progress, or anything that means "I'm not done but I want to walk away cleanly and pick up later without losing context." Also use proactively at the end of a long planning or brainstorming session when the user signals they're stopping but haven't yet captured the state. Even if a ROADMAP.md already exists, use this skill to bring it up to date with the latest session and regenerate the RESUME-PROMPT.md and docs/session-state.md.
---

# Pause Project

## Purpose

When a user steps away from a project mid-flight, the thing that's hardest to
recover isn't the artifacts already on disk — it's the **reasoning trail**: why
they chose path A over B, which questions are still open, what they were
about to do next. This skill captures that trail into three files designed to
make picking back up fast and clean:

1. **`docs/ROADMAP.md`** — durable project state: goal, decisions made,
   phased plan, open questions, out-of-scope.
2. **`RESUME-PROMPT.md`** at the project root — a short, pure-prompt file
   that a future Claude session (or `claude-resume` script) uses to reload
   context. Contains only the text to feed to Claude — no wrapper prose.
3. **`docs/session-state.md`** — the "what was done" context dump: decisions,
   pivots, file tree. Referenced from RESUME-PROMPT.md and read lazily.

Three files because they serve different readers. ROADMAP is for the human
to live with over time. RESUME-PROMPT.md is the one-shot vehicle — the
`claude-resume` command loads it into a fresh `claude` shell for you: it finds
the prompt (the nearest one at or above the cwd within the repo, else a picker
over every worktree, or scoped to a named worktree), copies it
to the clipboard, restores the saved flags from RESUME-FLAGS.md, and launches
`claude` in the right worktree. Pasting the prompt by hand into a new shell is
the manual fallback, not the default. session-state.md keeps the prompt short
by offloading context that Claude can read on demand.

## Contract: RESUME-PROMPT.md goes into a FRESH `claude` shell

RESUME-PROMPT.md is a **fresh-session prompt**, not a continuation prompt. It
must be pasted into a freshly-opened `claude` shell — not into a session that
has already been running. It's written as a cold start: a session that's already been
running already holds that context, so re-priming it there is redundant and
muddies the thread. Use it to open a fresh session, not to re-prime a warm one.

A SessionStart hook (the plugin's `resume-guard`)
enforces this: if a transcript already has ≥ 250K cache_read tokens AND the
first user prompt matches a RESUME pattern, the hook warns. Bypass with
`[marathon-ok]` in the prompt or `MARATHON_OK=1` in the environment.

When the user wants to resume, the command you report in step 13 is
`claude-resume` — it copies the prompt to the clipboard, restores the saved
flags from RESUME-FLAGS.md, and launches a fresh `claude` (in the correct
worktree when the checkpoint lives in one). Reporting that command is
mandatory. Manually opening a new terminal, running `claude`, and pasting the
prompt is the fallback only when `claude-resume` isn't installed — never a
substitute for reporting the command, and never into an already-running session.

## When this fires

The user explicitly or implicitly signals they're stopping work on the
current project but want to come back later. Triggering phrases include
"let's pause this", "park this for now", "I'll come back to this",
"capture this and stop", "save state", "set this aside", "shelve this",
"snapshot where we are". Don't wait for an exact phrase — if the user is
clearly winding down a substantial session and hasn't yet captured state,
offer to run this skill.

Do NOT fire for trivial one-off chats with nothing worth resuming. The
test: would a future Claude session, given only RESUME-PROMPT.md, be measurably
more useful than starting cold? If yes, run. If no, don't.

## What to produce

### File 1: `docs/ROADMAP.md`

Create the parent directory if needed. If a ROADMAP.md already exists,
update it in place — don't overwrite the existing decision log or
roadmap; merge the new state into it.

Use this structure (scale each section to actual content — short is fine):

```markdown
# <Project Name> — Roadmap

**Status:** <Paused YYYY-MM-DD — one-line reason> | Active | Blocked on X
**Owner:** <user, if known>
**Related docs:** <paths to specs, briefs, notes>

## Goal
<2–4 sentences. What is being built and why. Include the hard constraints
that shape every decision — cost cap, platform, deadline, single-user vs.
shared, etc.>

## Decision log
| Date | Decision | Why |
|------|----------|-----|
| YYYY-MM-DD | <decision> | <one-line reason — link to longer doc if needed> |

## Confirmed constraints
- <bullet list of things now treated as fixed>

## Findings so far
<Concise summary of any spike results, research, or exploration done this
session. Each finding should be self-contained — name the artifact, state
the result, link the source. The reader should not need to re-run
research to understand what's known.>

## Roadmap

### Phase 0 — <name>
- [ ] <task>
- [ ] <task>

### Phase 1 — <name>
- [ ] <task>

<...as many phases as fit. Phases should be independently shippable
chunks, not arbitrary slices. The goal is that "I finished Phase 2" means
something concrete.>

## Open questions / to research
Group by area. Each question should be answerable — vague open questions
become permanent fog. If a question has a current leaning, note it.

### <Area>
- [ ] <specific question, with current leaning if any>

## Out of scope
- <things explicitly NOT being built, with one-line reason if non-obvious>
```

### File 2: `RESUME-PROMPT.md`

Always at the project root. Contains only the text to paste into a fresh
`claude` shell — no wrapper prose, no "what was done" narrative, no
hard constraints (those live in ROADMAP.md). Target: under 150 words.
If it's longer, move content to `docs/session-state.md` and link it.

```markdown
I'm resuming <project name>. Read these files first, in order:
1. `docs/ROADMAP.md` — phased plan, decisions, open questions
2. `docs/session-state.md` — what was done in the last session

**Resume point:** <phase X, task Y — one sentence>

**First question to ask me:** <the single highest-leverage open ambiguity>
```

If no `docs/ROADMAP.md` exists (one-off session, experiment), omit the
file list and let the prompt stand alone.

---

### File 3: `docs/session-state.md`

Written alongside `docs/ROADMAP.md`. Captures context too long to inline
in RESUME-PROMPT.md. The resuming Claude session reads it lazily via file
tools — it doesn't appear in the initial prompt.

```markdown
# Session State — <Project Name>

**Session date:** YYYY-MM-DD
**Session summary:** <one sentence>

## What was done

<Concise bullet list. Each bullet: artifact name + result + why it matters.>

## What pivoted and why

<If the session changed direction, the reason is the most important thing
to preserve. Future sessions will forget why and waste time re-deriving it.>

## Current file tree

<Trimmed output of files modified this session.>

## Decisions made

| Decision | Why |
|----------|-----|
| <decision> | <one-line reason> |
```

For very large sessions, additional supporting files (e.g.,
`docs/decisions-log.md`) can be added and linked from RESUME-PROMPT.md.

## How to fill these in well

The artifacts are only as good as the synthesis behind them. Before
writing, take one pass through the conversation history with these
questions in mind:

- **What was decided?** Anything the user agreed to, picked between
  options, or ruled out. Decisions belong in the decision log even if
  they feel obvious now — they won't be obvious in two months.
- **What pivoted?** If the session changed direction (e.g., abandoned
  one platform for another), the *reason* for the pivot is the single
  most important thing to capture. Future-you will forget why and waste
  hours re-deriving it.
- **What's still open?** Anything the user explicitly deferred, anything
  surfaced as a question and not answered, anything you (Claude) noticed
  as a gap. Be specific — "figure out auth" is useless; "decide whether
  Cloudflare Access satisfies claude.ai's OAuth discovery, or whether to
  self-host an OAuth provider" is useful.
- **What's the next concrete step?** Resume points are not "continue the
  project" — they're "do task X in phase Y, after deciding Z." If you
  can't write a concrete next step, the project isn't ready to pause
  cleanly; flag this to the user.

## Compaction resistance

Context compaction can fire at any time during a long session. If it fires
while this skill is gathering context but before files are written, the
checkpoint is lost. To prevent this:

1. **Front-load writes** — write minimal but valid checkpoint files to disk
   as the very first tool calls, before any analysis or summarization.
2. **Commit immediately** — each file write is followed by a git commit so
   that even if compaction interrupts mid-skill, something useful is on disk.
3. **Enrich after** — once the safety net is committed, enrich the files
   with full session context in a follow-up commit or amend.
4. **Confirm with SHA** — the final message includes the commit SHA so the
   user can verify the checkpoint landed.

A sparse checkpoint ("session ended, branch X, last commit Y") is infinitely
better than a missing one.

## Process

### Phase 1: Immediate safety net (do this FIRST, before any summarization)

1. **Locate the project root.** Usually the current working directory.
   If there's ambiguity (e.g., the user is in a parent dir), ask.

2. **Gather minimal context quickly** — branch name, last commit SHA,
   and a one-line summary of what was being worked on. Do NOT do a full
   conversation skim yet. This should take minimal git commands
   (e.g., `git log -1 --oneline`).

3. **Write `RESUME-PROMPT.md` stub** at the project root — a minimal
   but valid checkpoint. Example:

   ```markdown
   I'm resuming <project name>. Read these files first, in order:
   1. `docs/ROADMAP.md` — phased plan, decisions, open questions
   2. `docs/session-state.md` — what was done in the last session

   **Resume point:** <branch name>, last commit: <short SHA> — <one-line summary>

   **First question to ask me:** What should we pick up next?
   ```

4. **Write `docs/session-state.md` stub** — minimal valid file:

   ```markdown
   # Session State — <Project Name>

   **Session date:** YYYY-MM-DD
   **Branch:** <branch name>
   **Last commit:** <full SHA>
   **Session summary:** <one sentence from commit log or best guess>

   ## What was done

   - See git log for this session's commits

   ## Status

   Checkpoint written under context pressure. Full details may follow in
   a subsequent commit if the session continues.
   ```

5. **Commit immediately** — but only the checkpoint files, and only in a
   git repo. This is an exception to the usual "don't auto-commit" rule:
   the whole point is durability under compaction pressure, and the write
   to disk (not the commit) is the real safety net, so the commit must
   never disturb the user's other work.

   - First guard on git: `git rev-parse --git-dir 2>/dev/null` — if this
     fails, the files are already safe on disk; skip the commit and note
     that in the final report.
   - Stage **only** the checkpoint files, never `git add -A`/`git add .`:
     ```bash
     git add RESUME-PROMPT.md docs/session-state.md
     git commit -m "checkpoint: safety-net stub"
     ```
     (Scoped staging is critical — the user may have unrelated modified or
     untracked files in the tree that must not be swept into this commit.)

   After this commit, even if compaction fires, the user has a valid (if
   sparse) checkpoint on disk.

### Phase 2: Full enrichment (proceed only if context remains available)

6. **Skim the conversation** for the four questions (decisions, pivots,
   open questions, next step). If the project doesn't yet have a clear
   goal, decision log, or roadmap structure already in chat, ask the user
   one question to lock down anything ambiguous. Skip if everything is
   already clear from context.

7. **Check for existing `docs/ROADMAP.md`.** If it exists, update in
   place; preserve prior decision-log entries and prior roadmap items
   that are still relevant.

8. **Write `docs/ROADMAP.md`** following the structure above (or update
   in place if it already exists).

9. **Enrich `docs/session-state.md`** — replace the stub with full
   content: what was done, pivots + reasons, current file tree, decisions.

10. **Enrich `RESUME-PROMPT.md`** — replace the stub with the full
    prompt (under 150 words, referencing docs/ROADMAP.md and
    docs/session-state.md).

11. **Write `RESUME-FLAGS.md`** at the project root (alongside
    `RESUME-PROMPT.md`). This file tells `claude-resume` which CLI flags
    to restore when launching the next session. Ask the user what mode and
    model they want for the resumed session (or infer from the current
    session if obvious). One flag per line; comments (`#`) and blank lines
    are ignored. Example:

    ```markdown
    # Session flags for claude-resume
    --enable-auto-mode
    --model claude-opus-4-8
    --remote-control
    ```

    | Setting | Flag |
    |---------|------|
    | Auto mode | `--enable-auto-mode` |
    | Model | `--model <model-id>` (e.g. `claude-opus-4-8`, `claude-sonnet-4-6`) |
    | Permission mode | `--permission-mode <mode>` (when not implied by auto) |
    | Remote control | `--remote-control` (restore remote-control access for the session) |

    **Important:** Use `--enable-auto-mode` for auto mode, **not**
    `--permission-mode auto`. The latter is unreliable — when the GrowthBook
    `tengu_auto_mode_config.enabled` flag is unreachable at startup it
    defaults to `'disabled'` and auto is silently dropped.

    **Remote control:** There is no programmatic way to detect whether
    remote control is active in the current session — you **must ask the
    user** ("Was remote control active this session? Should it be restored
    on resume?"). Only add `--remote-control` when the user confirms.
    Users who want remote control on every session can set it globally via
    `/config` → "Enable Remote Control for all sessions" instead.
    Two caveats to mention when you add it: `--remote-control` requires
    Claude Code v2.1.51+ (older CLIs reject it as an unknown arg and the
    resume will fail to launch), and on resume it opens a **new** remote
    session rather than reconnecting the previous one (native reconnect only
    happens with `claude --resume`/`--continue`, which this flow doesn't use).

    If the user doesn't want any special flags, skip this file (or delete
    an existing one).

12. **Commit the enrichment** (git repos only) with message
    `checkpoint: enrich with full session context`. Stage **only** the
    checkpoint files — same scoping rule as step 5, never `git add -A`:
    ```bash
    git add RESUME-PROMPT.md docs/session-state.md docs/ROADMAP.md RESUME-FLAGS.md
    git commit -m "checkpoint: enrich with full session context"
    ```
    (Include only the files this run actually wrote; drop `RESUME-FLAGS.md`
    if you skipped it.) Note the commit SHA.

### Phase 3: Confirmation

13. **Report to the user** with:
    - The commit SHA(s) confirming the checkpoint landed
    - Which files were created/updated
    - The single top resume question
    - **The exact `claude-resume` command to run** — required. This is how the
      user resumes; never omit it, and never tell the user only to paste the
      prompt by hand.

    Build the resume command:
    a. Run `git rev-parse --git-dir 2>/dev/null` to detect git context.
    b. If the output is `.git` (primary worktree) or not a git repo → the command
       is `claude-resume`, run from **inside the project's own directory**: it uses
       the nearest RESUME-PROMPT.md at or above the cwd, within the repo. From
       elsewhere in a repo that holds several prompts it shows a picker instead.
       When the project is a sub-directory of a repo with other resume prompts,
       lead with the explicit-path form below.
    c. If the output contains `/worktrees/` (a linked worktree — **including when
       the project lives in a subdirectory of that worktree**, e.g.
       `experiments/<name>/`) → get the worktree's on-disk basename with
       `basename "$(git rev-parse --show-toplevel)"` and use
       `claude-resume --worktree <basename>`. `claude-resume` finds
       RESUME-PROMPT.md at **any depth** inside that worktree and forwards
       `--worktree` to `claude` so the resumed session runs in it.

    State the command explicitly, e.g.
    "Run `claude-resume --worktree ci-reviewer-repro` from the repo."

    **Belt-and-suspenders fallback.** Also give the explicit-path form, in case
    the worktree holds several prompts or the user is on an older `claude-resume`.
    Put the prompt path FIRST (a leading non-flag argument is what `claude-resume`
    treats as the prompt file), then the flag, using the absolute path to the
    RESUME-PROMPT.md you wrote:
    `claude-resume <abs-path>/RESUME-PROMPT.md --worktree <basename>`.

    Manual paste (open a fresh terminal, run `claude`, paste the prompt) is only a
    last resort when `claude-resume` isn't installed — see the Contract above.

## What good looks like

The test is: a fresh Claude session, given only `RESUME-PROMPT.md` (and
the files it references), can ask the *right* first clarifying question —
not a generic "what would you like to do?" but something that demonstrates
it has reloaded the specific state, pivots, and next decisions of this project.

If you can't honestly say RESUME-PROMPT.md passes that test, tighten
the resume point sentence and the "First question to ask me" line until it does.

## What to avoid

- **Don't dump the conversation.** Summarize. Future-you doesn't want
  to re-read the chat; they want the *result* of the chat.
- **Don't invent structure that isn't there.** If the project has no
  phases yet, don't fabricate Phase 0–5 to look thorough. One
  "next steps" section is fine if that's all the state warrants.
- **Don't overwrite without merging.** Existing ROADMAP content is
  signal from past sessions. Treat it as authoritative for anything
  not contradicted by the current session.
- **Don't write RESUME-PROMPT.md in third person.** It's spoken by
  the future user ("I'm resuming…"), not about them.
- **Don't put context in RESUME-PROMPT.md that belongs in session-state.md.**
  The prompt should be < 150 words. If you're writing "what was done" prose
  into the prompt, move it to docs/session-state.md and add a file reference.
