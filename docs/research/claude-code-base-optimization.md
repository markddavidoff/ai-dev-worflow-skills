# Shrinking the stable base: skills, MCP, CLAUDE.md

`context-cost-economics.md` makes the stable base — system prompt, CLAUDE.md, tool schemas, loaded
files — the variable that decides whether continuing, compacting, or refreshing wins. This is the
practical follow-up: concrete, current-Claude-Code-build levers for keeping that base small, so a
fresh session starts cheap and the inflection point favors "just continue" more often.

**Version caveats throughout:** these are current-build mechanisms, confirmed against a live guide
agent rather than asserted from training data. Tool Search is stable from v2.1.210+; availability on
Bedrock/Vertex/Foundry varies by model. Confirm the exact setting keys against your installed
version before scripting a profile from this doc.

## Skills: only the index is always-on

At session start, Claude Code loads only each skill's name and description (the frontmatter) into
context — roughly a line or two per skill, combined into one always-on index. The full `SKILL.md`
body loads only when that skill is actually invoked. Two consequences follow directly:

- **A skill's body size barely matters to the base.** A 20KB `SKILL.md` with a one-line description
  costs about that one line until it fires.
- **The number of active skills matters a lot.** Every enabled skill adds its description to the
  always-on index, and that index is re-read as part of the cached base on every turn.

So the lever isn't trimming skill bodies — it's reducing how many skills' *descriptions* are loaded
for a given session, or shrinking the descriptions themselves:

- **`skillOverrides` in settings** — set a skill to `off`, `user-invocable-only`, or `name-only`.
  The latter two keep the skill available to invoke by name while dropping its full description
  from the model's index. This genuinely removes content from the cached base.
- **Per-skill frontmatter** `disable-model-invocation: true` / `user-invocable: false`.
- **`/skill-doctor`** to find skills that are installed but never actually invoked, and disable them.
- **Not a lever:** splitting skills across per-directory `.claude/skills/` locations only
  reorganizes where they live on disk — their descriptions still accumulate in the same index.

## MCP tool schemas: mostly handled already

Each connected MCP server can inject its tools' full JSON schemas into the base — historically a
much larger contributor than skill descriptions. As of current models (Claude 4.5+), this is largely
already solved:

- **Tool Search is on by default** and defers MCP tool schemas out of the base entirely — Claude
  fetches a schema on demand via a tool-search call instead of carrying every connected server's
  full tool list in context on every turn. No configuration is required for this to be active.
- **A direct consequence:** with tool search active, connecting or removing an MCP server does
  *not* invalidate the prompt cache the way it used to, because the schemas were never in the
  cached prefix to begin with.
- **Further scoping, if still needed:** `.mcp.json` at project scope loads only that project's
  servers rather than inheriting a user-level set of servers you don't need for this work.

The practical takeaway: check whether tool search is actually active for your model/platform before
spending effort manually curating MCP server connections — on a supported model, the schema bloat
this was meant to prevent may already not be happening.

## CLAUDE.md: hierarchy and exclusion, not imports

CLAUDE.md files are discrete — there's no `@import` or in-file lazy-loading mechanism. A given
CLAUDE.md file either loads in full or doesn't load at all. The levers are about which files load,
not about loading parts of one file:

- **Start the session from the subdirectory you're actually working in.** Claude Code loads the
  root CLAUDE.md plus every ancestor directory's CLAUDE.md on the path to your cwd, but *not*
  sibling subtrees. Starting deeper in the tree skips whatever CLAUDE.md content lives in subtrees
  you won't touch this session.
- **Split a monolithic root CLAUDE.md into per-directory files.** Subdirectory CLAUDE.md content
  then loads only when a session is actually working in that subtree, rather than unconditionally
  at every session's start.
- **`claudeMdExcludes` globs in settings** skip matching files entirely, for trees you know you
  never need loaded.
- **Path-scoped rules** (`.claude/rules/*.md` with `paths:` frontmatter) defer specialized guidance
  until a file matching that path is actually accessed, rather than loading it unconditionally with
  the rest of the base.

## Where to start

The three highest-leverage, lowest-effort moves, in order:

1. **Start sessions from the subdirectory you're working in** — zero setup, immediate effect, no
   risk of losing access to anything (ancestor CLAUDE.md still loads).
2. **Run `/skill-doctor` and disable skills you don't actually invoke** — evidence-based, not a
   guess; let actual invocation history drive the disable list rather than assuming a skill is
   unused.
3. **Set `claudeMdExcludes` for subtrees you know you never touch from a given project.**

All three remove content from the cached base rather than merely reorganize it, and none of them
require touching MCP configuration, which — on a tool-search-enabled model — is likely not the
bottleneck it used to be.
