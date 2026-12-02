#!/usr/bin/env python3
"""Validate .claude-plugin/marketplace.json for the ai-dev-worflow-skills marketplace.

Checks:
- the file is valid JSON (parsed with json.load, not a regex/string check)
- top-level "name" is "ai-dev-worflow-skills"
- "plugins" is a non-empty list
- every entry has a "name" and a "source" of the form "./plugins/<name>"
- every entry's resolved source path exists on disk, relative to the repo root
- plugin names are unique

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

    if data.get("name") != "ai-dev-worflow-skills":
        fail(f'expected name == "ai-dev-worflow-skills", got {data.get("name")!r}')

    plugins = data.get("plugins")
    if not isinstance(plugins, list) or not plugins:
        fail(f'expected "plugins" to be a non-empty list, got {plugins!r}')

    seen_names = set()
    for plugin in plugins:
        name = plugin.get("name")
        if not name:
            fail(f"plugin entry missing a name: {plugin!r}")
        if name in seen_names:
            fail(f"duplicate plugin name: {name!r}")
        seen_names.add(name)

        source = plugin.get("source")
        if source != f"./plugins/{name}":
            fail(f'plugin {name!r}: expected source == "./plugins/{name}", got {source!r}')

        source_path = REPO_ROOT / source
        if not source_path.exists():
            fail(f"plugin {name!r}: source path does not exist on disk: {source_path}")

    print(f"PASS: marketplace.json is valid and {len(plugins)} plugin source(s) resolve")


if __name__ == "__main__":
    main()
