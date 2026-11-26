#!/usr/bin/env python3
"""Validate the session-continuity plugin's resume-guard hook.

Checks:
- plugins/session-continuity/hooks/resume-guard/resume-guard.py exists and
  `python3 -m py_compile` succeeds on it
- the source text contains NONE of: "hook_logger", "log_event",
  "sys.path.insert" (the dead telemetry coupling stripped out)
- the source text DOES still contain "THRESHOLD", "RESUME_RE", and "BYPASS"
  (the warn/block nudge logic is preserved)

Exits non-zero with a clear message on any failure; prints a pass line on
success.
"""
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
PLUGIN_DIR = REPO_ROOT / "plugins" / "session-continuity"
HOOK_DIR = PLUGIN_DIR / "hooks" / "resume-guard"
HOOK_SCRIPT = HOOK_DIR / "resume-guard.py"

FORBIDDEN_SUBSTRINGS = (
    "hook_logger",
    "log_event",
    "sys.path.insert",
)

REQUIRED_SUBSTRINGS = (
    "THRESHOLD",
    "RESUME_RE",
    "BYPASS",
)


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    sys.exit(1)


def check_py_compile(path: Path) -> None:
    result = subprocess.run(
        [sys.executable, "-m", "py_compile", str(path)],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        fail(f"python3 -m py_compile failed for {path}:\n{result.stderr}")


def main() -> None:
    if not HOOK_SCRIPT.exists():
        fail(f"expected file not found: {HOOK_SCRIPT}")

    check_py_compile(HOOK_SCRIPT)

    text = HOOK_SCRIPT.read_text(encoding="utf-8")

    for forbidden in FORBIDDEN_SUBSTRINGS:
        if forbidden in text:
            fail(f"{HOOK_SCRIPT} still contains forbidden substring: {forbidden!r}")

    for required in REQUIRED_SUBSTRINGS:
        if required not in text:
            fail(f"{HOOK_SCRIPT} is missing required substring: {required!r}")

    print("PASS: resume-guard.py is present, compiles, and telemetry coupling is stripped")


if __name__ == "__main__":
    main()
