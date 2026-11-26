#!/usr/bin/env python3
"""Validate the session-continuity plugin's bundled CLIs.

Checks:
- plugins/session-continuity/cli/claude-resume/claude-resume exists
- plugins/session-continuity/cli/claude-resume/install.sh exists
- plugins/session-continuity/cli/paused-sessions/paused_sessions.py exists
- plugins/session-continuity/cli/paused-sessions/install.sh exists
- `bash -n` succeeds on claude-resume/claude-resume and
  claude-resume/install.sh (syntax check only, no execution)
- `python3 -m py_compile` succeeds on paused-sessions/paused_sessions.py

Exits non-zero with a clear message on any failure; prints a pass line on
success.
"""
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
PLUGIN_DIR = REPO_ROOT / "plugins" / "session-continuity"
CLI_DIR = PLUGIN_DIR / "cli"
CLAUDE_RESUME_DIR = CLI_DIR / "claude-resume"
PAUSED_SESSIONS_DIR = CLI_DIR / "paused-sessions"


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    sys.exit(1)


def check_exists(path: Path) -> None:
    if not path.exists():
        fail(f"expected file not found: {path}")


def check_bash_syntax(path: Path) -> None:
    result = subprocess.run(
        ["bash", "-n", str(path)],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        fail(f"bash -n failed for {path}:\n{result.stderr}")


def check_py_compile(path: Path) -> None:
    result = subprocess.run(
        [sys.executable, "-m", "py_compile", str(path)],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        fail(f"python3 -m py_compile failed for {path}:\n{result.stderr}")


def main() -> None:
    claude_resume_script = CLAUDE_RESUME_DIR / "claude-resume"
    claude_resume_install = CLAUDE_RESUME_DIR / "install.sh"
    paused_sessions_script = PAUSED_SESSIONS_DIR / "paused_sessions.py"
    paused_sessions_install = PAUSED_SESSIONS_DIR / "install.sh"

    check_exists(claude_resume_script)
    check_exists(claude_resume_install)
    check_exists(paused_sessions_script)
    check_exists(paused_sessions_install)

    check_bash_syntax(claude_resume_script)
    check_bash_syntax(claude_resume_install)
    check_py_compile(paused_sessions_script)

    print("PASS: claude-resume and paused-sessions CLIs are present and syntactically valid")


if __name__ == "__main__":
    main()
