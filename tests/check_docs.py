#!/usr/bin/env python3
"""Validate top-level docs for the ai-development-skills marketplace.

Checks:
- README.md exists and is non-empty
- PROVENANCE.md exists and is non-empty

Exits non-zero with a clear message on any failure; prints a pass line on
success.
"""
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
README_PATH = REPO_ROOT / "README.md"
PROVENANCE_PATH = REPO_ROOT / "PROVENANCE.md"


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    sys.exit(1)


def main() -> None:
    if not README_PATH.exists():
        fail(f"README not found at {README_PATH}")
    if not README_PATH.read_text(encoding="utf-8").strip():
        fail(f"README is empty: {README_PATH}")

    if not PROVENANCE_PATH.exists():
        fail(f"PROVENANCE not found at {PROVENANCE_PATH}")
    if not PROVENANCE_PATH.read_text(encoding="utf-8").strip():
        fail(f"PROVENANCE is empty: {PROVENANCE_PATH}")

    print("PASS: README.md and PROVENANCE.md are present and non-empty")


if __name__ == "__main__":
    main()
