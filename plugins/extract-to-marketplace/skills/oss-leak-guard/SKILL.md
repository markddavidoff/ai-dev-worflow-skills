---
name: oss-leak-guard
description: >
  Use before publishing or open-sourcing a repository, or before its first public
  push, to scan the working tree for material that should never ship publicly:
  absolute or home-directory paths, issue-tracker references, internal URLs,
  symlinks with absolute targets or pointing into a tooling checkout,
  operator-confirmed domain vocabulary, and withheld assets. Trigger on "check this repo for leaks before open-sourcing",
  "pre-publish sanitize", "is it safe to make this repo public", "scan for private
  paths before I push this publicly", "sanitize before the first public push", or
  any request to vet a repo for public release. Runs a fail-closed gate
  (`scan-static.sh` + `scan-confirmed.sh` via `gate.sh`), surfaces candidate private
  vocabulary for the operator to confirm (`discover-vocab.sh`), and flags when the
  git history itself is a leak risk (`detect-history.sh`). Stack-agnostic — works on
  any repo, any language. Hands off to `oss-surface-polish` once clean.
---

# oss-leak-guard

Scans a repository's working tree for material that should not ship in a public
release: leaked paths, tracker references, internal URLs, symlinks with absolute
targets or pointing into a tooling checkout, and any domain-specific vocabulary or
asset the operator has flagged as private. Every
scanner here detects and reports; none of them edit a scanned file, and none of
them touch git history. The operator applies every fix and runs every destructive
step themselves.

## When this fires

Before a repository's first public push, before flipping a repo from private to
public, or on any request to check, sanitize, or vet a repo ahead of open-sourcing
it.

## Workflow

Run the steps in order. Treat the whole run as the publish gate — don't advise a
push until step 6 is clean or deliberately skipped per its own rule.

### 1. Baseline scan

Run `scripts/gate.sh <root>`. It runs `scripts/scan-static.sh` and
`scripts/scan-confirmed.sh` together and prints one grouped report. Exit 0 means
"no leaks"; exit 1 means findings exist (read the report); exit 2 means an
operational error (bad root, a scanner crashed) — treat that as a tooling problem,
not a clean bill. Run `scripts/scan-static.sh <root>` directly when you want its
raw tab-delimited output (`CATEGORY<TAB>path<TAB>line<TAB>detail`) for one category
in isolation.

### 2. Discover candidate vocabulary

Run `scripts/discover-vocab.sh <root>`. It prints ranked candidates
(`SCORE<TAB>TERM`, highest first) — frequency weighted toward capitalized and
identifier-shaped tokens. This is candidate surfacing, not a precision filter:
present the ranked list to the operator and ask which terms are genuinely private
(codenames, internal project names, person names). The script is advisory only and
always exits 0; it never blocks anything by itself.

### 3. Record confirmed terms

For each term or asset the operator confirms, append an entry to
`<root>/.oss-leak-guard.blocklist` (create it if absent — it's gitignored, so it
never ships):

- `term:<text>` — a literal, case-sensitive string. Any file content matching it is
  reported as `DOMAIN_VOCAB`.
- `glob:<pattern>` — a path glob, relative to `<root>`, for assets to withhold
  entirely. A matching file is reported as `WITHHELD_ASSET`.

Extend this file across runs. Never overwrite an operator's prior confirmations
without asking first.

### 4. Enforce the confirmed list

Run `scripts/scan-confirmed.sh <root>` (or let `gate.sh` run it as part of the next
pass of step 1). With no blocklist file, or an empty one, it skips cleanly and
exits 0 — expected before step 3 has run, not an error. The blocklist path resolves,
in order: an explicit argument, the `OSS_LEAK_GUARD_BLOCKLIST_FILE` environment
variable, then the default `<root>/.oss-leak-guard.blocklist`.

### 5. Iterate to green

Re-run `scripts/gate.sh <root>` after every round of fixes. This skill only ever
points at a finding (`path:line: detail`) and suggests what the fix looks like —
remove the path, replace the term, delete the asset, redirect the symlink. The
operator edits the flagged files; this skill never edits a scanned file itself.
Loop steps 2 through 5 until `gate.sh` reports "no leaks".

### 5b. Independent-install sanity (only when applicable)

If the repo is itself installable as a plugin, skill, or package — not every repo
is — verify it resolves non-empty once installed into a fresh, isolated config
directory, separate from any real install location. Skip this step cleanly, with a
one-line note why, for a repo that isn't installable in that sense (a library, a
script collection, a dataset).

### 6. History check

Run `scripts/detect-history.sh <root>`. Silence and exit 0 means the history is
already fresh enough to publish as-is. The token `RECOMMEND_CLEAN_INIT` means the
repo has more than one commit, and its history may carry leaks this working-tree
scan can't see — old commits, reverted secrets, prior private names.

When it recommends a clean-init, *advise, don't perform*, a nuke-and-remake from
the sanitized snapshot already confirmed clean in steps 1 through 5:

1. Copy the current, sanitized working tree to a new location, outside the old
   `.git` directory.
2. `git init` a fresh repository there.
3. Commit the sanitized tree as a single initial commit.
4. Push that fresh repository as the public one.
5. Discard the old repository's history.

The operator runs every one of these steps, especially the last. This skill never
runs a history-rewriting or history-deleting git command itself.

### 7. Hand off

Once the gate is clean — and history is handled, if step 6 flagged it — hand off to
the `oss-surface-polish` skill to generate and triage the repo's public-facing
surface (README, LICENSE, CONTRIBUTING, and the rest).

## Scripts

| Script | Role |
|---|---|
| `scripts/scan-static.sh` | Deterministic leak scanner: absolute/home paths, tracker refs, internal URLs, risky symlinks. |
| `scripts/discover-vocab.sh` | Advisory candidate-term surfacing for the operator to confirm. |
| `scripts/scan-confirmed.sh` | Enforces the operator-confirmed blocklist (`.oss-leak-guard.blocklist`). |
| `scripts/gate.sh` | Runs the static and confirmed scanners together; owns the fail-closed pass/fail decision and the grouped report. |
| `scripts/detect-history.sh` | Flags when git history itself is a leak risk and a clean-init is worth recommending. |

## What this skill never does

- Never edits a scanned file. Every fix is a suggestion; the operator applies it.
- Never rewrites or deletes git history. Step 6 only recommends; the operator acts.
- Never ships private vocabulary itself. The confirmed blocklist is gitignored and
  built at run time, per repo — nothing in this skill's own files names any
  specific project's private terms.
