#!/usr/bin/env bats
# extract-to-marketplace/tests/skill-structure.bats
#
# Structural contract tests for SKILL.md: the frontmatter Claude Code parses to
# decide when to trigger this skill, and the body documenting the confirm-gated
# workflow it drives. Guards against a SKILL.md that exists but is missing the
# pieces it depends on at runtime — its own name, a description, references to
# every script in the pipeline, both delegated oss-publish skills, and the
# stop-and-ask-before-publish rule.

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

@test "frontmatter has a non-empty name: extract-to-marketplace" {
  fm="$(frontmatter)"
  name_value=$(printf '%s\n' "$fm" | awk -F': *' '/^name:/{print $2; exit}')
  [ -n "$name_value" ]
  [ "$name_value" = "extract-to-marketplace" ]
}

@test "frontmatter has a non-empty description" {
  desc="$(description_text | tr -d '[:space:]')"
  [ -n "$desc" ]
}

@test "body references analyze-deps.sh" {
  grep -q 'analyze-deps\.sh' "$SKILL_MD"
}

@test "body references vendor.sh" {
  grep -q 'vendor\.sh' "$SKILL_MD"
}

@test "body references propose-groups.sh" {
  grep -q 'propose-groups\.sh' "$SKILL_MD"
}

@test "body references scaffold-plugin.sh" {
  grep -q 'scaffold-plugin\.sh' "$SKILL_MD"
}

@test "body references verify-install.sh" {
  grep -q 'verify-install\.sh' "$SKILL_MD"
}

@test "body references the oss-leak-guard delegated skill" {
  grep -q 'oss-leak-guard' "$SKILL_MD"
}

@test "body references the oss-surface-polish delegated skill" {
  grep -q 'oss-surface-polish' "$SKILL_MD"
}

@test "body states the stop-and-ask-before-publish rule" {
  grep -qi 'stop and ask' "$SKILL_MD"
}
