#!/usr/bin/env bats
# extract-to-marketplace/tests/scaffold-plugin.bats
#
# TDD tests for scaffold-plugin.sh, the plugin/marketplace scaffolder step.
# Every fixture is a throwaway skill dir + marketplace dir built fresh under
# $BATS_TEST_TMPDIR with neutral placeholder names (plugin-x, plugin-a,
# skill-a, skill-b, ...) — nothing here touches this repo or any real
# marketplace.
#
# Schema under test (see marketplace-schema-reference.md): a local,
# co-located marketplace —
#   <marketplace-dir>/.claude-plugin/marketplace.json
#   <marketplace-dir>/plugins/<plugin-name>/.claude-plugin/plugin.json
#   <marketplace-dir>/plugins/<plugin-name>/skills/<skill-name>/...
# marketplace.json "source" is the local relative string
# "./plugins/<plugin-name>", never the remote git-subdir object form.
#
# JSON assertions below parse the produced files with python3 (never just
# `grep`/exit-code checks), so a field mismatch fails the test even if the
# script exits 0 and the file happens to parse.

SCAFFOLD="$BATS_TEST_DIRNAME/../scripts/scaffold-plugin.sh"
TAB=$'\t'

has_line() {
  printf '%s\n' "$output" | grep -F -q -x -- "$1"
}

# $1 = json file path, $2 = python expression evaluated against the loaded
# dict `d`. e.g. py_field "$f" "d['plugins'][0]['name']"
py_field() {
  python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
print(eval(sys.argv[2]))
' "$1" "$2"
}

make_skill() {
  # $1 = dir to create, $2 = skill name used in the placeholder SKILL.md body
  mkdir -p "$1"
  printf '# %s\n\nPlaceholder skill body.\n' "$2" > "$1/SKILL.md"
}

@test "scaffolds a plugin dir in the expected layout with a valid manifest" {
  marketplace="$BATS_TEST_TMPDIR/mp1"
  skill_a="$BATS_TEST_TMPDIR/src1/skill-a"
  make_skill "$skill_a" "skill-a"

  run "$SCAFFOLD" "$marketplace" "plugin-x" "$skill_a"

  [ "$status" -eq 0 ]
  has_line "PLUGIN${TAB}plugin-x${TAB}${marketplace}/plugins/plugin-x"

  # ---- layout ----
  [ -d "$marketplace/plugins/plugin-x/skills/skill-a" ]
  [ -f "$marketplace/plugins/plugin-x/skills/skill-a/SKILL.md" ]
  diff -q "$skill_a/SKILL.md" "$marketplace/plugins/plugin-x/skills/skill-a/SKILL.md"
  [ -f "$marketplace/plugins/plugin-x/.claude-plugin/plugin.json" ]
  [ -f "$marketplace/.claude-plugin/marketplace.json" ]

  # ---- plugin.json is a valid manifest with the documented defaults ----
  plugin_json="$marketplace/plugins/plugin-x/.claude-plugin/plugin.json"
  [ "$(py_field "$plugin_json" "d['name']")" = "plugin-x" ]
  [ "$(py_field "$plugin_json" "d['version']")" = "0.0.1" ]
  [ "$(py_field "$plugin_json" "d['license']")" = "MIT" ]
  [ "$(py_field "$plugin_json" "d['author']['name']")" = "Unknown" ]
  [ "$(py_field "$plugin_json" "d['author']['email']")" = "unknown@example.com" ]
  [ -n "$(py_field "$plugin_json" "d['description']")" ]

  # ---- marketplace.json has exactly this one plugin entry, matching ----
  mp_json="$marketplace/.claude-plugin/marketplace.json"
  [ "$(py_field "$mp_json" "len(d['plugins'])")" = "1" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['name']")" = "plugin-x" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['source']")" = "./plugins/plugin-x" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['description']")" = "$(py_field "$plugin_json" "d['description']")" ]
}

@test "creates a fresh marketplace.json when none exists, honoring MARKETPLACE_* overrides" {
  marketplace="$BATS_TEST_TMPDIR/mp2"
  skill_c="$BATS_TEST_TMPDIR/src2/skill-c"
  make_skill "$skill_c" "skill-c"

  [ ! -e "$marketplace" ]

  MARKETPLACE_NAME="custom-mp" \
  MARKETPLACE_OWNER_NAME="Custom Owner" \
  MARKETPLACE_OWNER_EMAIL="custom@example.com" \
  MARKETPLACE_DESCRIPTION="Custom marketplace description." \
    run "$SCAFFOLD" "$marketplace" "plugin-z" "$skill_c"

  [ "$status" -eq 0 ]

  mp_json="$marketplace/.claude-plugin/marketplace.json"
  [ -f "$mp_json" ]
  [ "$(py_field "$mp_json" "d['name']")" = "custom-mp" ]
  [ "$(py_field "$mp_json" "d['owner']['name']")" = "Custom Owner" ]
  [ "$(py_field "$mp_json" "d['owner']['email']")" = "custom@example.com" ]
  [ "$(py_field "$mp_json" "d['metadata']['description']")" = "Custom marketplace description." ]
  [ "$(py_field "$mp_json" "len(d['plugins'])")" = "1" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['name']")" = "plugin-z" ]
}

@test "extends an existing marketplace.json, preserving prior entries and top-level keys" {
  marketplace="$BATS_TEST_TMPDIR/mp3"
  mkdir -p "$marketplace/.claude-plugin"
  mp_json="$marketplace/.claude-plugin/marketplace.json"
  cat > "$mp_json" <<'JSON'
{
  "name": "existing-mp",
  "owner": { "name": "Existing Owner", "email": "owner@example.com" },
  "metadata": { "description": "Existing marketplace." },
  "plugins": [
    { "name": "plugin-a", "source": "./plugins/plugin-a", "description": "First plugin." }
  ]
}
JSON

  skill_b="$BATS_TEST_TMPDIR/src3/skill-b"
  make_skill "$skill_b" "skill-b"

  run "$SCAFFOLD" "$marketplace" "plugin-b" "$skill_b"

  [ "$status" -eq 0 ]

  # top-level keys untouched — this is the Review-Focus case: the EXTEND
  # path must never fall back to MARKETPLACE_* defaults when a real
  # marketplace.json is already present.
  [ "$(py_field "$mp_json" "d['name']")" = "existing-mp" ]
  [ "$(py_field "$mp_json" "d['owner']['name']")" = "Existing Owner" ]
  [ "$(py_field "$mp_json" "d['owner']['email']")" = "owner@example.com" ]
  [ "$(py_field "$mp_json" "d['metadata']['description']")" = "Existing marketplace." ]

  # prior plugin entry preserved exactly, new one appended after it
  [ "$(py_field "$mp_json" "len(d['plugins'])")" = "2" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['name']")" = "plugin-a" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['source']")" = "./plugins/plugin-a" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['description']")" = "First plugin." ]
  [ "$(py_field "$mp_json" "d['plugins'][1]['name']")" = "plugin-b" ]
  [ "$(py_field "$mp_json" "d['plugins'][1]['source']")" = "./plugins/plugin-b" ]

  # new plugin actually scaffolded on disk alongside the preserved entry
  [ -f "$marketplace/plugins/plugin-b/.claude-plugin/plugin.json" ]
  [ -f "$marketplace/plugins/plugin-b/skills/skill-b/SKILL.md" ]
}

@test "exits non-zero on a duplicate plugin name, without clobbering marketplace.json or writing the new plugin" {
  marketplace="$BATS_TEST_TMPDIR/mp4"
  mkdir -p "$marketplace/.claude-plugin"
  mp_json="$marketplace/.claude-plugin/marketplace.json"
  cat > "$mp_json" <<'JSON'
{
  "name": "existing-mp",
  "owner": { "name": "Existing Owner", "email": "owner@example.com" },
  "metadata": { "description": "Existing marketplace." },
  "plugins": [
    { "name": "plugin-x", "source": "./plugins/plugin-x", "description": "Already here." }
  ]
}
JSON
  before="$BATS_TEST_TMPDIR/mp4-before.json"
  cp "$mp_json" "$before"

  skill_d="$BATS_TEST_TMPDIR/src4/skill-d"
  make_skill "$skill_d" "skill-d"

  run "$SCAFFOLD" "$marketplace" "plugin-x" "$skill_d"

  [ "$status" -ne 0 ]

  # no clobber: marketplace.json is byte-for-byte unchanged
  diff -q "$before" "$mp_json"

  # the duplicate check runs before any plugin directory is created
  [ ! -e "$marketplace/plugins/plugin-x" ]
}

@test "exits non-zero on a malformed existing marketplace.json, without clobbering it" {
  marketplace="$BATS_TEST_TMPDIR/mp5"
  mkdir -p "$marketplace/.claude-plugin"
  mp_json="$marketplace/.claude-plugin/marketplace.json"
  printf '{ "name": "broken-mp", "plugins": [ not valid json\n' > "$mp_json"
  before="$BATS_TEST_TMPDIR/mp5-before.json"
  cp "$mp_json" "$before"

  skill_e="$BATS_TEST_TMPDIR/src5/skill-e"
  make_skill "$skill_e" "skill-e"

  run "$SCAFFOLD" "$marketplace" "plugin-e" "$skill_e"

  [ "$status" -ne 0 ]
  diff -q "$before" "$mp_json"
  [ ! -e "$marketplace/plugins/plugin-e" ]
}

@test "usage error when called with fewer than 3 arguments" {
  run "$SCAFFOLD"
  [ "$status" -ne 0 ]

  run "$SCAFFOLD" "$BATS_TEST_TMPDIR/mp6"
  [ "$status" -ne 0 ]
}

@test "marketplace.json is not committed when the plugin scaffold fails after validation passes, and a clean retry then succeeds" {
  # Review-Focus fix: validation (duplicate/malformed check) must pass
  # read-only before anything is created, but the marketplace.json WRITE
  # itself must not commit until the plugin dir + skill copy + plugin.json
  # have ALL succeeded too — otherwise a mid-scaffold failure permanently
  # locks the plugin name behind the duplicate guard with no clean retry.
  if [ "$(id -u)" -eq 0 ]; then
    skip "cannot simulate an unreadable file as root"
  fi

  marketplace="$BATS_TEST_TMPDIR/mp7"
  skill_f="$BATS_TEST_TMPDIR/src7/skill-f"
  make_skill "$skill_f" "skill-f"

  # A second file inside the (otherwise valid) skill dir that `cp` cannot
  # read. The skill dir itself passes the up-front existence/SKILL.md
  # check and marketplace.json validation passes too (there's nothing to
  # validate yet — this is a fresh marketplace) — the failure happens
  # strictly during the later skill-copy step.
  printf 'unreadable\n' > "$skill_f/secret.txt"
  chmod 000 "$skill_f/secret.txt"

  run "$SCAFFOLD" "$marketplace" "plugin-f" "$skill_f"
  first_status="$status"

  chmod 644 "$skill_f/secret.txt"

  [ "$first_status" -ne 0 ]

  mp_json="$marketplace/.claude-plugin/marketplace.json"
  # Fresh-marketplace case: the commit must never have happened, so the
  # file doesn't exist at all — not "exists but doesn't list plugin-f".
  [ ! -f "$mp_json" ]

  # Retry with the same plugin name, source now readable: must succeed
  # cleanly, proving the first failure left no duplicate-name lock behind.
  run "$SCAFFOLD" "$marketplace" "plugin-f" "$skill_f"

  [ "$status" -eq 0 ]
  [ -f "$mp_json" ]
  [ "$(py_field "$mp_json" "len(d['plugins'])")" = "1" ]
  [ "$(py_field "$mp_json" "d['plugins'][0]['name']")" = "plugin-f" ]
  [ -f "$marketplace/plugins/plugin-f/.claude-plugin/plugin.json" ]
  [ -f "$marketplace/plugins/plugin-f/skills/skill-f/secret.txt" ]
}

@test "rejects a plugin name that isn't a single path segment" {
  marketplace="$BATS_TEST_TMPDIR/mp8"
  skill_g="$BATS_TEST_TMPDIR/src8/skill-g"
  make_skill "$skill_g" "skill-g"

  run "$SCAFFOLD" "$marketplace" "../escape" "$skill_g"
  [ "$status" -ne 0 ]
  [ ! -e "$marketplace" ]

  run "$SCAFFOLD" "$marketplace" "nested/name" "$skill_g"
  [ "$status" -ne 0 ]
}
