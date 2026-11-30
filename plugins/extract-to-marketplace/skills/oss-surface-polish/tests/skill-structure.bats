#!/usr/bin/env bats
# oss-surface-polish/tests/skill-structure.bats
#
# Structural contract tests for SKILL.md: the frontmatter Claude Code parses to
# decide when to trigger this skill, and the body documenting the workflow the
# skill drives. Guards against a SKILL.md that exists but is missing the pieces
# it depends on at runtime — its own name, a description, and references to the
# scripts, templates, and DX-review persona it tells the operator to run.

SKILL_MD="$BATS_TEST_DIRNAME/../SKILL.md"

# Print the text strictly between the first and second "---" frontmatter
# delimiters. Empty output (not an error) when SKILL.md is missing, empty, or
# has no closing delimiter — callers assert on the content, not on this helper.
frontmatter() {
  [ -f "$SKILL_MD" ] || return 0
  awk '
    NR == 1 && $0 == "---" { c = 1; next }
    c == 1 && $0 == "---" { exit }
    c == 1 { print }
  ' "$SKILL_MD"
}

# Print only the description value's text, whether written inline
# ("description: text") or as a YAML block scalar ("description: >" / "|"
# followed by indented lines). A bare block-scalar indicator with no indented
# content below it prints nothing.
description_text() {
  frontmatter | awk '
    /^description:/ {
      on = 1
      sub(/^description:[[:space:]]*/, "")
      if ($0 !~ /^[|>][+-]?[0-9]*$/ && $0 != "") print
      next
    }
    on && /^[A-Za-z0-9_-]+:/ { on = 0 }
    on { print }
  '
}

@test "SKILL.md exists" {
  [ -f "$SKILL_MD" ]
}

@test "SKILL.md opens with a YAML frontmatter block" {
  [ -f "$SKILL_MD" ]
  [ "$(sed -n '1p' "$SKILL_MD")" = "---" ]
  fm="$(frontmatter)"
  [ -n "$fm" ]
}

@test "frontmatter has a non-empty name: oss-surface-polish" {
  fm="$(frontmatter)"
  name_value=$(printf '%s\n' "$fm" | awk -F': *' '/^name:/{print $2; exit}')
  [ -n "$name_value" ]
  [ "$name_value" = "oss-surface-polish" ]
}

@test "frontmatter has a non-empty description" {
  desc="$(description_text | tr -d '[:space:]')"
  [ -n "$desc" ]
}

@test "body references inventory.sh" {
  grep -q 'inventory\.sh' "$SKILL_MD"
}

@test "body references triage.sh" {
  grep -q 'triage\.sh' "$SKILL_MD"
}

@test "body references the templates" {
  grep -qi 'templates' "$SKILL_MD"
}

@test "body references the DX review persona" {
  grep -q 'oss-dx-consumer\.persona' "$SKILL_MD"
}
