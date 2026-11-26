import os
import sys

import pytest

# Make paused_sessions.py importable when running pytest from paused-sessions/.
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# Templates copy the real pause-project/SKILL.md output shape verbatim.
RESUME_PROMPT_TMPL = """I'm resuming {name}. Read these files first, in order:
1. `docs/ROADMAP.md` — phased plan, decisions, open questions
2. `docs/session-state.md` — what was done in the last session

**Resume point:** {resume_point}

**First question to ask me:** {first_question}
"""

ROADMAP_TMPL = """# {name} — Roadmap

**Status:** {status}
**Owner:** Test

## Goal
Placeholder goal.
"""


def write_pause_project(root, name, *, resume_point, first_question,
                        status=None, flags=None):
    """Write a real-shaped pause-file set into `root`. Returns `root`."""
    os.makedirs(root, exist_ok=True)
    with open(os.path.join(root, "RESUME-PROMPT.md"), "w", encoding="utf-8") as f:
        f.write(RESUME_PROMPT_TMPL.format(
            name=name, resume_point=resume_point, first_question=first_question))
    if status is not None:
        docs = os.path.join(root, "docs")
        os.makedirs(docs, exist_ok=True)
        with open(os.path.join(docs, "ROADMAP.md"), "w", encoding="utf-8") as f:
            f.write(ROADMAP_TMPL.format(name=name, status=status))
    if flags is not None:
        with open(os.path.join(root, "RESUME-FLAGS.md"), "w", encoding="utf-8") as f:
            f.write("# Session flags for claude-resume\n" + "\n".join(flags) + "\n")
    return root


@pytest.fixture
def pause_factory():
    return write_pause_project
