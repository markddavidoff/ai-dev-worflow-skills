#!/usr/bin/env python3
"""Validate .claude-plugin/marketplace.json for the ai-development-skills marketplace.

Checks:
- the file is valid JSON (parsed with json.load, not a regex/string check)
- top-level "name" is "ai-development-skills"
- "plugins" has exactly one entry
- that entry's "name" is "session-continuity" and "source" is
  "./plugins/session-continuity"
- the resolved source path exists on disk, relative to the repo root

Exits non-zero with a clear message on any failure; prints a pass line on success.
"""
import json
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = REPO_ROOT / ".claude-plugin" / "marketplace.json"


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    sys.exit(1)


def main() -> None:
    if not MANIFEST_PATH.exists():
        fail(f"manifest not found at {MANIFEST_PATH}")

    try:
        with MANIFEST_PATH.open("r", encoding="utf-8") as f:
            data = json.load(f)
    except json.JSONDecodeError as e:
        fail(f"manifest is not valid JSON: {e}")

    if data.get("name") != "ai-development-skills":
        fail(f'expected name == "ai-development-skills", got {data.get("name")!r}')

    plugins = data.get("plugins")
    if not isinstance(plugins, list):
        fail(f'expected "plugins" to be a list, got {type(plugins).__name__}')

    if len(plugins) != 1:
        fail(f"expected exactly one plugin entry, got {len(plugins)}")

    plugin = plugins[0]

    if plugin.get("name") != "session-continuity":
        fail(f'expected plugin name == "session-continuity", got {plugin.get("name")!r}')

    source = plugin.get("source")
    if source != "./plugins/session-continuity":
        fail(f'expected plugin source == "./plugins/session-continuity", got {source!r}')

    source_path = REPO_ROOT / source
    if not source_path.exists():
        fail(f"plugin source path does not exist on disk: {source_path}")

    print("PASS: marketplace.json is valid and session-continuity plugin source resolves")


if __name__ == "__main__":
    main()
