---
name: extract-to-marketplace
description: >
  Use to carve a named subset of this monorepo's skills into one or more
  installable Claude Code plugins and land them in a marketplace — a new
  standalone repo, or an existing marketplace the operator already has push
  access to. Trigger on "extract these skills into a plugin", "publish this
  skill publicly", "carve this out into its own marketplace", "turn X into a
  shareable plugin", "spin this off for other people to install", or any
  request to take tooling built here and ship it as an installable package
  elsewhere. Builds and reports the subset's dependency graph
  (analyze-deps.sh), vendors only operator-approved dependencies (vendor.sh),
  proposes plugin groupings (propose-groups.sh), scaffolds each plugin plus
  its marketplace.json (scaffold-plugin.sh), runs `oss-leak-guard` and
  `oss-surface-polish` on the result, and proves each bundle actually
  installs in isolation (verify-install.sh) before recommending a
  destination. Every outward action — creating a repo, pushing, opening a
  PR — stops and asks first.
---

# extract-to-marketplace

Turns a named subset of this monorepo's skills into installable Claude Code
plugins and publishes them. It closes the loop `oss-leak-guard` and
`oss-surface-polish` leave open: those two make an *existing* repo safe and
presentable; this skill *produces* that repo (or plugin) from a slice of the
monorepo, then calls them as its sanitize-and-polish steps.

## When this fires

Any time a subset of this monorepo's skills should become something other
people can install: a one-off public release, a shared internal marketplace
contribution, or a standalone repo spun off from tooling that started here.

## Guardrails (read before running any step)

These hold for the whole run, not just one step:

- **Never vendor an unapproved dependency.** Every outside reference the
  dependency graph turns up gets vendored only after the operator approves
  it by name. A declined or unreviewed dependency is reported as `UNMET` —
  it never ships silently and it never gets dropped silently either.
- **Never publish past a red `oss-leak-guard` gate.** A staged bundle moves
  to step 7 (destination) and step 8 (publish) only once `oss-leak-guard`
  reports clean. A publish path that skips the gate is a defect in the run,
  not an acceptable shortcut.
- **Never push, create a repo, or open a PR without explicit operator
  confirmation.** Step 8 stops and asks before every one of those actions,
  every run — no exception for a run that "looks routine."
- **A bundle "installs" only when `verify-install.sh` actually PASSED (exit
  0).** Never infer a pass from the scaffold succeeding, the leak guard
  being clean, or the plugin "looking right." Exit 2 (SKIPPED — `claude` was
  not on PATH) is NOT a pass; report it as unverified, not as installed.

## Workflow

Run the steps in order. Steps 2, 3, 4, 6, 7, and 8 each stop for an operator
decision before moving on — this is a confirm-gated pipeline, not a
run-to-completion script.

### 1. Select the subset

The operator names one or more top-level skill directories in this repo
(e.g. `foo-skill bar-skill`). This list is the input to every later step and
the node set the dependency graph gets built from.

Pick a working directory for this run and keep using the same one across
every later step — for example `extract-to-marketplace/runs/<run-slug>/`,
which this skill's `.gitignore` already excludes from version control. Two
subdirectories are enough: `staging/` (one plain copy of each selected skill
directory, named exactly like its source — the precondition `vendor.sh`
expects) and `marketplace/` (where `scaffold-plugin.sh` lays out the
published result).

### 2. Build and report the dependency graph

Run:

```
extract-to-marketplace/scripts/analyze-deps.sh <repo-root> <skill-dir>...
```

This is a report, not a gate — it writes nothing and always exits 0. Save
its tab-delimited output (`<skill>\t<ref-kind>\t<class>\t<target>`) to a file
in the run's working directory; `propose-groups.sh` in step 4 reads that
exact file. Present the findings grouped by `<class>`:

- `inside-subset` — already covered by the selected skills; no action.
- `outside-subset` — points at another skill in this repo that wasn't
  selected.
- `outside-repo` — an `external-deps.toml` entry, or a symlink that escapes
  the repo entirely.

The `outside-subset` and `outside-repo` findings are exactly what step 3
needs the operator to decide on.

### 3. Operator approves the vendor set

Walk every `outside-subset` / `outside-repo` finding with the operator and
write an approved-list file: one `<target>` value per line, taken verbatim
from the graph (blank lines and `#` comments are ignored). Then, once
`staging/` holds a plain copy of each selected skill directory, run:

```
extract-to-marketplace/scripts/vendor.sh <repo-root> <staging-dir> <approved-list-file>
```

Report every `VENDORED` line as confirmation that a dependency now has a
real, in-bundle copy. Report every `UNMET` line as a dependency the operator
declined, or never reviewed — the bundle will not install standalone until
it is either approved and re-run, or deliberately left out and documented as
a requirement the installer must satisfy themselves. `vendor.sh` exits 0
only when every outside reference is vendored; a non-zero exit means `UNMET`
lines remain, full stop.

### 4. Propose plugin groupings

Run:

```
extract-to-marketplace/scripts/propose-groups.sh <graph-file>
```

against the same graph file saved in step 2 — this reads the graph only, it
never re-scans the staged bundle. It prints `GROUP\t<group-id>\t<skill>`
lines clustering skills that reference each other or share an outside
dependency. Present the grouping to the operator: they confirm it as-is,
split a group into two plugins, or merge two groups into one. A single run
can end with one plugin or several — the final grouping is whatever the
operator confirms, not necessarily the script's raw proposal.

### 5. Scaffold each plugin

For each confirmed group, run:

```
extract-to-marketplace/scripts/scaffold-plugin.sh <marketplace-dir> <plugin-name> <skill-dir>...
```

passing the *staged* (vendored) skill directories from step 3, one
`scaffold-plugin.sh` call per plugin, all pointed at the same
`<marketplace-dir>`. The first call creates
`.claude-plugin/marketplace.json` fresh; every later call extends it,
preserving every prior plugin entry untouched. A duplicate plugin name or a
malformed existing `marketplace.json` is rejected with no write at all —
fix the name or the file and re-run; a rejected or failed run never leaves
`marketplace.json` half-written.

### 6. Sanitize, polish, verify

Run, per scaffolded plugin (or marketplace-wide where a step's own skill
says to):

1. **`oss-leak-guard`** to a clean gate. It only ever reports a finding; the
   operator applies every fix. Do not move past this step while the gate
   still reports anything.
2. **`oss-surface-polish`** to draft or check the plugin's public surface
   (README, LICENSE note, CONTRIBUTING, SECURITY, ...) and run its
   first-five-minutes DX review.
3. `extract-to-marketplace/scripts/verify-install.sh <marketplace-dir> <plugin-name>`
   for each plugin, once leak-guard and surface-polish are both done.
   Read its exit code, not its stdout alone:
   - **0 — PASS.** A real, isolated `claude plugin install` resolved a
     non-empty `SKILL.md` for this plugin. This is the only result that
     counts as "installs."
   - **1 — FAILED.** Read stderr for why (a bad `marketplace.json`, a
     failed install, an install that resolved empty) and fix it before
     re-running.
   - **2 — SKIPPED.** `claude` was not on `PATH` in this environment, so the
     real install never ran. Report this as *unverified*, never as a pass —
     this result proves nothing either way.

### 7. Recommend a destination

Read `extract-to-marketplace/known-marketplaces.toml` — the operator's
maintained set of marketplaces they have push access to. For each confirmed
plugin, recommend one of:

- a **new standalone marketplace repo**, when the plugin (or plugin set) has
  no existing thematic home among the known marketplaces, or
- **contributing into a known marketplace**, when its `theme` fits the
  plugin and the operator has push access per its entry.

Present the recommendation and the one-line reason; the operator confirms it
or names a different target, including one not yet in the config (offer to
add it as a new entry once that marketplace exists).

### 8. Stop and ask, then publish

**Stop and ask** before any outward action — creating a public repo,
pushing a branch, opening a PR against a marketplace repo. State the exact
action and the confirmed destination, and wait for explicit approval. Only
after the operator approves:

- **New repo** — create it, push the scaffolded marketplace directory as
  its initial content, and report the repo URL.
- **Known marketplace, `contribution_mode = "push"`** — commit the new
  plugin entry and its directory to a branch of that marketplace repo and
  push it; report the branch and commit.
- **Known marketplace, `contribution_mode = "pr"`** — open a PR instead of
  pushing directly; report the PR URL.

Never take any of these three actions without that explicit go-ahead, on
that specific action, every run — a prior run's approval does not carry
forward to this one.

## Scripts

| Script | Role |
|---|---|
| `scripts/analyze-deps.sh` | Dependency-graph analyzer: reports every reference the selected subset makes outside itself. Report only, always exits 0. |
| `scripts/vendor.sh` | Copies operator-approved dependencies into the staging bundle; reports `VENDORED` / `UNMET`. Non-zero exit iff any `UNMET` remains. |
| `scripts/propose-groups.sh` | Clusters the selected skills into candidate plugin groups from the dependency graph. Proposal only, always exits 0. |
| `scripts/scaffold-plugin.sh` | Lays out one plugin in the Claude Code plugin format and writes or extends the marketplace's `marketplace.json`. |
| `scripts/verify-install.sh` | Real, isolated `claude plugin install` proof. Exit 0 PASS / 1 FAILED / 2 SKIPPED — SKIPPED is never a pass. |

## Delegated skills

- **`oss-leak-guard`** — scans the staged bundle for private material
  (absolute/home paths, tracker references, internal URLs, risky symlinks,
  confirmed private vocabulary) before anything ships. Detect-and-report
  only; the operator applies every fix.
- **`oss-surface-polish`** — drafts and triages the plugin's public-facing
  surface (README, LICENSE note, CONTRIBUTING, SECURITY, ...) and runs the
  first-five-minutes DX review, once `oss-leak-guard` is clean.

## Known marketplaces

`known-marketplaces.toml` is the operator's maintained set of marketplace
repos they have push access to — see that file for the documented shape
(name, repo, the path inside the repo holding `marketplace.json`, push
access, contribution mode, and a theme hint). It ships empty of real
entries; the operator adds to it as they gain push access to marketplaces
worth considering as contribution targets.

## What this skill never does

- Never vendors a dependency the operator didn't name as approved.
- Never publishes a bundle that hasn't passed `oss-leak-guard` clean.
- Never creates a repo, pushes, or opens a PR without the operator's
  explicit confirmation of that exact action, every run.
- Never reports a plugin as "installs" on anything short of a `PASS` (exit
  0) from `verify-install.sh` — a `SKIPPED` run is unverified, not a pass.
