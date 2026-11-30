---
name: oss-surface-polish
description: >
  Use to build or check a repository's public-facing surface — README, LICENSE,
  CONTRIBUTING, SECURITY, NOTICE, CODE_OF_CONDUCT, and onboarding docs — before
  or while open-sourcing it. Trigger on "polish this repo's public surface", "is
  this repo ready for strangers", "is this ready to open-source", "generate a
  README/LICENSE/CONTRIBUTING", "what's missing before we publish this", "would
  a stranger be able to clone and run this", or any request to get a repo's
  onboarding and compliance docs into shape. Normally runs after `oss-leak-guard`
  reports clean — this skill builds public-facing content, it doesn't scan for
  leaked private material. Runs an inventory of expected surface files
  (`inventory.sh`), drafts the missing ones from templates, triages the files
  that already exist for common gaps (`triage.sh`), then runs a developer-
  experience review pass through the `oss-dx-consumer.persona` lens to surface
  first-five-minutes friction. Stack-agnostic — works on any repo, any language.
---

# oss-surface-polish

Builds and checks the files a stranger reads before they trust or adopt a
repository: README, LICENSE, CONTRIBUTING, SECURITY, NOTICE, CODE_OF_CONDUCT,
and onboarding docs. Where `oss-leak-guard` keeps private material from
shipping, this skill makes what *does* ship worth reading — drafting what's
missing, flagging what's present but thin, and reviewing the whole first-run
experience from a newcomer's seat.

## When this fires

Before or during open-sourcing a repository, once `oss-leak-guard` has reported
a clean gate — or standalone, any time someone asks what's missing from a
repo's public surface, wants a first draft of a README/LICENSE/CONTRIBUTING,
or wants to know whether a stranger could clone and run the project in about
five minutes.

## Workflow

Run the steps in order.

### 1. Inventory

Run `scripts/inventory.sh <root>`. It prints one tab-delimited line per
expected surface file — `PRESENT<TAB><name>` or `MISSING<TAB><name>` — for
README, LICENSE, CONTRIBUTING, SECURITY, NOTICE, CODE_OF_CONDUCT, and
ONBOARDING. It's a report, not a gate: it never edits anything and always
exits 0.

### 2. Generate drafts for MISSING files

For each name `inventory.sh` reports MISSING, write a first draft from the
matching file in `templates/`:

| Missing name | Template |
|---|---|
| README | `templates/README.md.tmpl` |
| CONTRIBUTING | `templates/CONTRIBUTING.md.tmpl` |
| SECURITY | `templates/SECURITY.md.tmpl` |
| NOTICE | `templates/NOTICE.md.tmpl` |
| CODE_OF_CONDUCT | `templates/CODE_OF_CONDUCT.md.tmpl` |
| LICENSE | `templates/LICENSE-note.md` (a note on choosing a license, not a license itself — license choice is the operator's call) |
| ONBOARDING | no template; point the operator at the README's Quickstart or a tutorial doc |

Every template opens with an HTML comment marking it a generated draft and
listing the placeholders to fill in. Writing these files is this skill's job —
generation, not leak-scanning — so it's in scope here even though
`oss-leak-guard` never edits a scanned file. Copy the template to its real
filename at `<root>`, leave the draft comment and every `<PLACEHOLDER>` in
place, and tell the operator which files are new drafts that still need
filling in before publishing.

### 3. Triage PRESENT files

Run `scripts/triage.sh <root>`. It checks the files that already exist against
the heuristics in `triage-checklist.md` and prints one `TRIAGE<TAB>name<TAB>gap`
line per failed check; exit is non-zero iff at least one gap was found.

Triage coverage today is **README, CONTRIBUTING, and SECURITY only** — line-
count-for-substance and, for README, a Quickstart/Getting-Started heading;
for SECURITY, a disclosure contact. LICENSE, NOTICE, CODE_OF_CONDUCT, and
ONBOARDING are inventoried but have no triage heuristics yet (see
`triage-checklist.md`'s "Not yet checked" section for why). Report gaps as
found; don't imply a file passed triage when it was never checked.

### 4. DX review pass

Run a developer-experience review carrying the
`personas/oss-dx-consumer.persona` lens — a stranger who just found this repo
and has five minutes to decide whether to trust it. Either dispatch a
dedicated review sub-agent briefed with that persona file, or walk its
`focus_areas` and `concerns` as an inline checklist yourself. Produce ranked
friction findings answering one question: *could a stranger clone this and get
it running in about five minutes, with no surprises?* Cover at least:

- Does the install path work as documented, with an obvious first-run signal
  of success?
- Does the repo do anything to the user's system or data unasked, and is that
  disclosed before it happens?
- Will it act on work the user didn't intend it to touch (trigger/activation
  surprise)?
- Are errors and offline/degraded behavior legible, not cryptic?
- Can the user remove or opt out of it cleanly?

This review is **not** `spec-review` — `spec-review` is a multi-persona review
of a specification *document*; this is a hands-on experience walkthrough of
the repo itself, using one persona tuned for first-contact adoption.

### 5. Report

Summarize: what's PRESENT vs MISSING, which drafts were generated and still
need filling in, triage gaps on PRESENT files (noting the three-file scope),
and the ranked DX friction findings. Leave every fix to the operator — this
skill drafts and reports, it doesn't decide what ships.

## Scripts and templates

| Path | Role |
|---|---|
| `scripts/inventory.sh` | Reports PRESENT/MISSING for the seven expected surface files. Always exits 0. |
| `scripts/triage.sh` | Flags quality gaps in PRESENT README, CONTRIBUTING, and SECURITY files. Exits non-zero iff it found a gap. |
| `templates/README.md.tmpl` | Draft README: Quickstart, Features, Installation, Usage, Configuration, Contributing, License. |
| `templates/CONTRIBUTING.md.tmpl` | Draft contributor guide: setup, making a change, submitting it, reporting bugs. |
| `templates/SECURITY.md.tmpl` | Draft security policy: supported versions, how to report a vulnerability, what to expect. |
| `templates/NOTICE.md.tmpl` | Draft NOTICE for third-party attributions. |
| `templates/CODE_OF_CONDUCT.md.tmpl` | Draft code of conduct. |
| `templates/LICENSE-note.md` | Guidance note for picking a license — not a license file itself. |
| `triage-checklist.md` | The heuristics `triage.sh` implements, and which surface files aren't covered yet. |
| `personas/oss-dx-consumer.persona` | The first-contact-adoption lens for the step 4 DX review. |

## What this skill never does

- Never scans for leaked private material — that's `oss-leak-guard`'s job, run
  before this skill, not after.
- Never decides what ships. Every generated draft stays a draft, marked as
  one, until the operator fills it in and removes the marker.
- Never claims triage coverage it doesn't have. Triage checks README,
  CONTRIBUTING, and SECURITY only; say so, every time.
