#!/usr/bin/env bash
# extract-to-marketplace/scripts/scaffold-plugin.sh
#
# Plugin/marketplace scaffolder for the extract-to-marketplace skill. Takes
# one or more already-staged, self-contained skill directories (the kind
# vendor.sh produces) and lays them out as an installable Claude Code
# plugin inside a marketplace directory, then writes or EXTENDS that
# marketplace's marketplace.json with an entry for the new plugin.
#
# Usage:
#   scaffold-plugin.sh <marketplace-dir> <plugin-name> <skill-dir>...
#
# <marketplace-dir> is created if it doesn't exist yet. Each <skill-dir> is
# a real directory on disk containing a SKILL.md and the rest of that
# skill's files (already self-contained — this script only copies, it
# never resolves or vendors dependencies). <skill-dir>'s basename becomes
# the skill's name inside the plugin.
#
# Layout produced (per marketplace-schema-reference.md, derived from a
# real installed local/co-located marketplace — not invented):
#
#   <marketplace-dir>/
#     .claude-plugin/
#       marketplace.json
#     plugins/
#       <plugin-name>/
#         .claude-plugin/
#           plugin.json
#         skills/
#           <skill-name>/        (one per <skill-dir> arg, contents copied in)
#             SKILL.md
#             ...
#
# marketplace.json shape (local/co-located form — "source" is a relative
# string, never the remote git-subdir object form third-party-repo
# marketplaces use):
#   {
#     "name": "...",
#     "owner": { "name": "...", "email": "..." },
#     "metadata": { "description": "..." },
#     "plugins": [
#       { "name": "...", "source": "./plugins/<plugin-name>", "description": "..." },
#       ...
#     ]
#   }
#
# plugin.json shape (plugins/<plugin-name>/.claude-plugin/plugin.json):
#   {
#     "name": "...", "version": "0.0.1", "description": "...",
#     "author": { "name": "...", "email": "..." }, "license": "MIT"
#   }
#
# WRITE vs EXTEND: if <marketplace-dir>/.claude-plugin/marketplace.json does
# not exist yet, it's created fresh with the new plugin as the sole
# plugins[] entry. If it already exists, it's read, validated, and the new
# plugin object is appended to its existing plugins[] array — every prior
# entry and every other top-level key (name/owner/metadata/...) is
# preserved untouched. A plugin name already present in plugins[] is a
# duplicate: nothing is written (no clobber) and this script exits
# non-zero. A marketplace.json that fails to parse as a JSON object, or
# whose "plugins" key is present but isn't an array, is malformed: also no
# write, non-zero exit.
#
# Two-phase commit (operation-level atomicity): the duplicate/malformed
# VALIDATION is read-only and runs — and must pass — BEFORE any plugin
# directory or file is created on disk, exactly as above. But the actual
# marketplace.json WRITE is staged to a temp file at that point and only
# COMMITTED (renamed into place) after the plugin directory, every skill
# copy, and plugin.json have ALL succeeded. If any of those later steps
# fails, the staged file is discarded (never renamed into place) and
# marketplace.json is left exactly as it was found — untouched, not
# partially written, and not listing a plugin whose files never landed.
# This matters because without it, a mid-scaffold failure (an unreadable
# skill file, a disk-full write, ...) would leave marketplace.json already
# claiming the new plugin while its directory/plugin.json were never
# created, permanently blocking a clean retry behind the duplicate-name
# guard. A rejected OR failed run always leaves the filesystem exactly as
# it found it, and a retry with the same plugin name after fixing the
# underlying problem works cleanly.
#
# JSON read/modify/write goes through `python3 -c` (present on this
# machine) rather than jq, to avoid adding a jq dependency to a script that
# may ship inside a published plugin.
#
# Defaults / env overrides for values an operator would normally supply —
# never hardcoded to a real person's name or email:
#   PLUGIN_VERSION           plugin.json "version"                default: 0.0.1
#   PLUGIN_DESCRIPTION       plugin.json "description" AND the    default: "Plugin '<plugin-name>'
#                            marketplace entry's "description"             scaffolded by extract-to-marketplace."
#   PLUGIN_AUTHOR_NAME       plugin.json "author.name"            default: Unknown
#   PLUGIN_AUTHOR_EMAIL      plugin.json "author.email"           default: unknown@example.com
#   PLUGIN_LICENSE           plugin.json "license"                default: MIT
#   MARKETPLACE_NAME         marketplace.json "name" (fresh only) default: <marketplace-dir> basename
#   MARKETPLACE_OWNER_NAME   marketplace.json "owner.name" (fresh only)   default: Unknown
#   MARKETPLACE_OWNER_EMAIL  marketplace.json "owner.email" (fresh only)  default: unknown@example.com
#   MARKETPLACE_DESCRIPTION  marketplace.json "metadata.description"      default: "Marketplace scaffolded
#                            (fresh only)                                          by extract-to-marketplace."
# The MARKETPLACE_* overrides are read only when marketplace.json doesn't
# exist yet. When EXTENDING an existing one, its own top-level fields are
# preserved verbatim and these env vars have no effect.
#
# Output contract: on success, one line to stdout:
#   PLUGIN\t<plugin-name>\t<plugin-dir>
#
# Strictly bash-3.2 compatible (no `declare -A` / associative arrays) —
# matches analyze-deps.sh / vendor.sh / propose-groups.sh's own portability
# requirement, since this script may ship inside a published plugin and
# run on stock macOS bash 3.2.

set -uo pipefail

usage() {
  echo "usage: scaffold-plugin.sh <marketplace-dir> <plugin-name> <skill-dir>..." >&2
}

if [ "$#" -lt 3 ]; then
  usage
  exit 1
fi

MARKETPLACE_DIR="$1"
PLUGIN_NAME="$2"
shift 2
SKILL_DIRS=("$@")

# <plugin-name> must be a single path segment — it becomes a directory
# name under plugins/, so a stray "/" or ".."/"." would escape that
# directory or collide with it outright.
case "$PLUGIN_NAME" in
  */*|.|..)
    echo "scaffold-plugin: invalid plugin name (must be a single path segment, not containing '/' and not '.' or '..'): $PLUGIN_NAME" >&2
    exit 1
    ;;
esac

for d in "${SKILL_DIRS[@]}"; do
  if [ ! -d "$d" ]; then
    echo "scaffold-plugin: no such skill dir: $d" >&2
    exit 1
  fi
  if [ ! -f "$d/SKILL.md" ]; then
    echo "scaffold-plugin: missing SKILL.md in skill dir: $d" >&2
    exit 1
  fi
done

mkdir -p "$MARKETPLACE_DIR" || exit 1
MARKETPLACE_ABS="$(cd "$MARKETPLACE_DIR" && pwd)" || exit 1

TAB=$'\t'

# ---- defaults / env overrides (see header) ----
PLUGIN_VERSION="${PLUGIN_VERSION:-0.0.1}"
PLUGIN_DESCRIPTION="${PLUGIN_DESCRIPTION:-Plugin '$PLUGIN_NAME' scaffolded by extract-to-marketplace.}"
PLUGIN_AUTHOR_NAME="${PLUGIN_AUTHOR_NAME:-Unknown}"
PLUGIN_AUTHOR_EMAIL="${PLUGIN_AUTHOR_EMAIL:-unknown@example.com}"
PLUGIN_LICENSE="${PLUGIN_LICENSE:-MIT}"

MARKETPLACE_NAME="${MARKETPLACE_NAME:-$(basename "$MARKETPLACE_ABS")}"
MARKETPLACE_OWNER_NAME="${MARKETPLACE_OWNER_NAME:-Unknown}"
MARKETPLACE_OWNER_EMAIL="${MARKETPLACE_OWNER_EMAIL:-unknown@example.com}"
MARKETPLACE_DESCRIPTION="${MARKETPLACE_DESCRIPTION:-Marketplace scaffolded by extract-to-marketplace.}"

PLUGIN_SOURCE="./plugins/$PLUGIN_NAME"

MARKETPLACE_CLAUDE_PLUGIN_DIR="$MARKETPLACE_ABS/.claude-plugin"
MARKETPLACE_JSON="$MARKETPLACE_CLAUDE_PLUGIN_DIR/marketplace.json"

mkdir -p "$MARKETPLACE_CLAUDE_PLUGIN_DIR" || exit 1

# ---- phase 1: validate marketplace.json (read-only) and STAGE the
# would-be write to a temp file — never the real path yet. Runs BEFORE any
# plugin directory or file is created, so a malformed-existing-file or
# duplicate-plugin-name rejection leaves the filesystem untouched. The temp
# file lives alongside marketplace.json (same directory) so the final
# commit below can be a same-filesystem atomic rename. ----
MARKETPLACE_STAGED="$(mktemp "$MARKETPLACE_CLAUDE_PLUGIN_DIR/.marketplace.json.staged.XXXXXX")" || exit 1
trap 'rm -f "$MARKETPLACE_STAGED"' EXIT

MARKETPLACE_UPDATE_PY=$(cat <<'PYEOF'
import json
import os
import sys

src_path = sys.argv[1]
staged_path = sys.argv[2]
plugin_name = sys.argv[3]
plugin_source = sys.argv[4]
plugin_description = sys.argv[5]
mp_name = sys.argv[6]
owner_name = sys.argv[7]
owner_email = sys.argv[8]
mp_description = sys.argv[9]

if os.path.exists(src_path):
    try:
        with open(src_path, "r") as f:
            data = json.load(f)
    except ValueError as exc:
        sys.stderr.write(
            "scaffold-plugin: malformed marketplace.json (%s): %s\n" % (src_path, exc)
        )
        sys.exit(1)
    if not isinstance(data, dict):
        sys.stderr.write(
            "scaffold-plugin: malformed marketplace.json (%s): "
            "top-level value is not an object\n" % src_path
        )
        sys.exit(1)
    plugins = data.get("plugins")
    if plugins is None:
        plugins = []
    if not isinstance(plugins, list):
        sys.stderr.write(
            "scaffold-plugin: malformed marketplace.json (%s): "
            "'plugins' is present but is not an array\n" % src_path
        )
        sys.exit(1)
    for entry in plugins:
        if isinstance(entry, dict) and entry.get("name") == plugin_name:
            sys.stderr.write(
                "scaffold-plugin: plugin '%s' already present in "
                "marketplace.json (%s)\n" % (plugin_name, src_path)
            )
            sys.exit(1)
    data["plugins"] = plugins
else:
    data = {
        "name": mp_name,
        "owner": {"name": owner_name, "email": owner_email},
        "metadata": {"description": mp_description},
        "plugins": [],
    }

data["plugins"].append(
    {
        "name": plugin_name,
        "source": plugin_source,
        "description": plugin_description,
    }
)

# Staged only — never written to src_path here. The caller commits this by
# renaming staged_path into place, and only once the rest of the scaffold
# (plugin dir, skill copies, plugin.json) has fully succeeded.
with open(staged_path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PYEOF
)

if ! python3 -c "$MARKETPLACE_UPDATE_PY" \
  "$MARKETPLACE_JSON" "$MARKETPLACE_STAGED" "$PLUGIN_NAME" "$PLUGIN_SOURCE" "$PLUGIN_DESCRIPTION" \
  "$MARKETPLACE_NAME" "$MARKETPLACE_OWNER_NAME" "$MARKETPLACE_OWNER_EMAIL" \
  "$MARKETPLACE_DESCRIPTION"; then
  exit 1
fi

# ---- phase 2: validation passed; now lay out the plugin directory
# itself. marketplace.json is still untouched at this point — only the
# staged temp file reflects the pending change. Any failure from here on
# exits non-zero without committing it (the EXIT trap discards the staged
# file), so marketplace.json stays exactly as it was found and a retry
# with the same plugin name is never blocked by a spurious duplicate. ----
PLUGIN_DIR="$MARKETPLACE_ABS/plugins/$PLUGIN_NAME"
PLUGIN_CLAUDE_PLUGIN_DIR="$PLUGIN_DIR/.claude-plugin"
PLUGIN_SKILLS_DIR="$PLUGIN_DIR/skills"

mkdir -p "$PLUGIN_CLAUDE_PLUGIN_DIR" "$PLUGIN_SKILLS_DIR" || exit 1

for d in "${SKILL_DIRS[@]}"; do
  skill_name="$(basename "$d")"
  dest="$PLUGIN_SKILLS_DIR/$skill_name"
  mkdir -p "$dest" || exit 1
  if ! cp -R "$d/." "$dest/" 2>/dev/null; then
    echo "scaffold-plugin: failed to copy skill dir $d to $dest" >&2
    exit 1
  fi
done

# ---- plugin.json ----
PLUGIN_JSON="$PLUGIN_CLAUDE_PLUGIN_DIR/plugin.json"

PLUGIN_MANIFEST_PY=$(cat <<'PYEOF'
import json
import sys

path = sys.argv[1]
name = sys.argv[2]
version = sys.argv[3]
description = sys.argv[4]
author_name = sys.argv[5]
author_email = sys.argv[6]
license_ = sys.argv[7]

data = {
    "name": name,
    "version": version,
    "description": description,
    "author": {"name": author_name, "email": author_email},
    "license": license_,
}

with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PYEOF
)

if ! python3 -c "$PLUGIN_MANIFEST_PY" \
  "$PLUGIN_JSON" "$PLUGIN_NAME" "$PLUGIN_VERSION" "$PLUGIN_DESCRIPTION" \
  "$PLUGIN_AUTHOR_NAME" "$PLUGIN_AUTHOR_EMAIL" "$PLUGIN_LICENSE"; then
  echo "scaffold-plugin: failed to write plugin.json: $PLUGIN_JSON" >&2
  exit 1
fi

# ---- phase 3: everything the plugin needs is on disk and succeeded —
# only now commit marketplace.json, via an atomic same-directory rename of
# the staged file prepared in phase 1. ----
if ! mv -f "$MARKETPLACE_STAGED" "$MARKETPLACE_JSON"; then
  echo "scaffold-plugin: failed to commit marketplace.json: $MARKETPLACE_JSON" >&2
  exit 1
fi

printf 'PLUGIN%s%s%s%s\n' "$TAB" "$PLUGIN_NAME" "$TAB" "$PLUGIN_DIR"
exit 0
