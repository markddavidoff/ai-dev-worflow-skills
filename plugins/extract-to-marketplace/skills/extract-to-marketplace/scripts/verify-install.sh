#!/usr/bin/env bash
# extract-to-marketplace/scripts/verify-install.sh
#
# Independent-install verification for a scaffolded marketplace + plugin
# (the output of scaffold-plugin.sh). This is the verification-integrity
# step: a bundle only counts as "installable" once a REAL
# `claude plugin marketplace add` + `claude plugin install` run has
# resolved it to a non-empty component inside an ISOLATED Claude config
# root. It never touches the operator's real, default Claude config dir.
#
# Usage:
#   verify-install.sh <marketplace-dir> <plugin-name>
#
# <marketplace-dir> is a marketplace root containing
# .claude-plugin/marketplace.json (the "name" field in that file is the
# marketplace id passed to `claude plugin install <plugin>@<marketplace>`).
# <plugin-name> must already be listed in that marketplace's plugins[].
#
# Isolation: CLAUDE_CONFIG_DIR is exported as a fresh `mktemp -d` directory
# for the whole run, so every `claude` invocation here reads/writes that
# throwaway config root instead of the real one. A `trap ... EXIT` removes
# the temp dir on every exit path (success, failure, or an early return),
# so no isolated state is ever left behind and the real, default Claude
# config dir is never read, written, or even referenced by this script.
#
# Exit status — three DISTINCT codes. SKIPPED is never reported as 0/PASS;
# a run that could not execute the real install is NOT a pass.
#   0  PASS     the plugin installed into the isolated config and resolved
#               non-empty (a SKILL.md was found under the isolated
#               CLAUDE_CONFIG_DIR tree for this plugin).
#   1  FAILED   a usage error, an unreadable/malformed marketplace.json, a
#               failed `claude plugin marketplace add`, a failed
#               `claude plugin install`, or an install that reported
#               success but resolved to no SKILL.md (empty).
#   2  SKIPPED  `claude` is not on PATH in this environment, so the real
#               install could not run at all. Distinct from both PASS and
#               FAILED on purpose — a skip is never evidence either way.
#
# Non-interactive: `claude plugin install` runs with --json -y so it never
# blocks on a confirmation prompt (harmless here — a local directory-source
# plugin declares no marketplace command to confirm).
#
# bash-3.2 safe (no `declare -A`), no jq — JSON field reads go through
# `python3 -c`, matching scaffold-plugin.sh's own convention.

set -uo pipefail

EXIT_PASS=0
EXIT_FAILED=1
EXIT_SKIPPED=2

usage() {
  echo "usage: verify-install.sh <marketplace-dir> <plugin-name>" >&2
}

if [ "$#" -ne 2 ]; then
  usage
  exit "$EXIT_FAILED"
fi

MARKETPLACE_DIR="$1"
PLUGIN_NAME="$2"

if ! command -v claude >/dev/null 2>&1; then
  echo "verify-install: SKIPPED (status $EXIT_SKIPPED) — claude is not on PATH; the real install was NOT run in this environment" >&2
  exit "$EXIT_SKIPPED"
fi

MARKETPLACE_ABS="$(cd "$MARKETPLACE_DIR" 2>/dev/null && pwd)"
if [ -z "$MARKETPLACE_ABS" ]; then
  echo "verify-install: FAILED — no such marketplace dir: $MARKETPLACE_DIR" >&2
  exit "$EXIT_FAILED"
fi

MARKETPLACE_JSON="$MARKETPLACE_ABS/.claude-plugin/marketplace.json"
if [ ! -f "$MARKETPLACE_JSON" ]; then
  echo "verify-install: FAILED — no marketplace.json under $MARKETPLACE_ABS/.claude-plugin" >&2
  exit "$EXIT_FAILED"
fi

MARKETPLACE_NAME="$(python3 -c '
import json, sys
try:
    with open(sys.argv[1]) as f:
        data = json.load(f)
except Exception:
    sys.exit(1)
name = data.get("name") if isinstance(data, dict) else None
if not name:
    sys.exit(1)
sys.stdout.write(str(name))
' "$MARKETPLACE_JSON")"
if [ -z "$MARKETPLACE_NAME" ]; then
  echo "verify-install: FAILED — could not read a \"name\" field from $MARKETPLACE_JSON" >&2
  exit "$EXIT_FAILED"
fi

CFG="$(mktemp -d)" || {
  echo "verify-install: FAILED — could not create an isolated CLAUDE_CONFIG_DIR" >&2
  exit "$EXIT_FAILED"
}
trap 'rm -rf "$CFG"' EXIT
export CLAUDE_CONFIG_DIR="$CFG"

echo "verify-install: isolated CLAUDE_CONFIG_DIR=$CFG (real Claude config untouched)"

if ! claude plugin marketplace add "$MARKETPLACE_ABS"; then
  echo "verify-install: FAILED — \`claude plugin marketplace add $MARKETPLACE_ABS\` failed" >&2
  exit "$EXIT_FAILED"
fi

if ! claude plugin install "$PLUGIN_NAME@$MARKETPLACE_NAME" --json -y; then
  echo "verify-install: FAILED — \`claude plugin install $PLUGIN_NAME@$MARKETPLACE_NAME\` failed" >&2
  exit "$EXIT_FAILED"
fi

if find "$CFG" -path "*/$PLUGIN_NAME/*/SKILL.md" 2>/dev/null | grep -q .; then
  echo "verify-install: PASS — $PLUGIN_NAME@$MARKETPLACE_NAME resolves non-empty (SKILL.md found under the isolated config)"
  exit "$EXIT_PASS"
fi

echo "verify-install: FAILED — $PLUGIN_NAME@$MARKETPLACE_NAME installed but resolved empty (no SKILL.md found under the isolated config)" >&2
exit "$EXIT_FAILED"
