# compact-to-file (skill)

Partitions a long, multi-topic Claude Code session into topic-partitioned context
files (`manifest.md` + per-topic files + `cross-topic-deps.md`) written to
`docs/context/`, so a fresh session resumes by lazy-loading only the relevant
topic instead of re-reading one giant `session-state.md`. Fires when pausing /
checkpointing a session that has covered 2+ distinct work threads and is large
(≥10K tokens / ≥40K chars). Extends the `pause-project` skill.

## Installation

This skill ships in the `session-continuity` plugin. Install the plugin from the
`ai-dev-worflow-skills` marketplace and the skill is discovered automatically —
`SKILL.md` is the skill body Claude reads.

## Uninstallation

Remove the `session-continuity` plugin. The skill writes nothing outside a target
project's `docs/context/` directory.
