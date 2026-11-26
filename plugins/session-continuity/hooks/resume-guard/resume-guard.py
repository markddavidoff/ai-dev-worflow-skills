#!/usr/bin/env python3
"""
SessionStart hook: warns when a RESUME prompt is loaded into an already-warm
session instead of a fresh one.

Fires when all three hold:
  - first-turn cache_read >= 250K — the session already holds substantial prior
    context (system context alone is typically only 50-80K, so 250K means a
    prior conversation is loaded)
  - the first user message matches the RESUME detection pattern
  - cache_creation < 10K — a high creation count means a fresh session warming
    its own cache, not a warm-session resume

WARN_ONLY = True  → print warning to stderr, exit 0 (no block).
WARN_ONLY = False → print warning to stderr, exit 2 (blocks).
"""
import json
import os
import re
import sys

WARN_ONLY = True
BYPASS = "[marathon-ok]"
THRESHOLD = 250_000
# If cache_creation is high, this is a fresh session warming its own cache — not a warm-session resume.
# A re-warmed session has low creation (content already in cache) and high read (content read from cache).
CREATION_FP_THRESHOLD = 10_000
# Anchored to explicit RESUME file/command references only. Bare "resume" and "paste this" dropped
# to reduce FP on casual phrasing.
RESUME_RE = re.compile(
    r"(?:^|\s)(?:RESUME-PROMPT\.md|RESUME\.md|claude-resume|"
    r"read\s+(?:and\s+)?(?:the\s+)?RESUME)",
    re.IGNORECASE,
)


def _user_text(d):
    msg = d.get("message", {}) or {}
    c = msg.get("content")
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        return "\n".join(
            (x.get("text") or "")
            for x in c
            if isinstance(x, dict) and x.get("type") == "text"
        )
    return ""


try:
    if os.environ.get("MARATHON_OK"):
        sys.exit(0)

    payload = json.loads(sys.stdin.read())
    transcript = payload.get("transcript_path", "")
    session_id = payload.get("session_id", "") or "unknown"
    if not transcript or not os.path.exists(transcript):
        sys.exit(0)

    total_cache = 0
    total_creation = 0
    first_user_text = None

    with open(transcript) as fh:
        for line in fh:
            try:
                d = json.loads(line)
            except Exception:
                continue
            t = d.get("type")
            if t == "assistant":
                u = (d.get("message", {}) or {}).get("usage", {}) or {}
                total_cache += u.get("cache_read_input_tokens", 0) or 0
                total_creation += u.get("cache_creation_input_tokens", 0) or 0
            elif t == "user" and first_user_text is None:
                first_user_text = _user_text(d)

    if BYPASS in (first_user_text or ""):
        sys.exit(0)

    if total_cache < THRESHOLD:
        sys.exit(0)

    # High cache_creation means new content is being freshly cached — this is a fresh session,
    # not a warm resume. Don't fire if the session is still warming up.
    if total_creation >= CREATION_FP_THRESHOLD:
        sys.exit(0)

    if not first_user_text or not RESUME_RE.search(first_user_text):
        sys.exit(0)

    print(
        f"RESUME pattern detected: loading a resume prompt into a warm session "
        f"({total_cache:,} cache_read, threshold {THRESHOLD:,}). "
        f"Open a fresh `claude` shell and paste the RESUME prompt there — "
        f"this session already has substantial prior context loaded. "
        f"Append {BYPASS} to your message (or set MARATHON_OK=1) to bypass.",
        file=sys.stderr,
    )
    sys.exit(0 if WARN_ONLY else 2)
except Exception:
    sys.exit(0)
