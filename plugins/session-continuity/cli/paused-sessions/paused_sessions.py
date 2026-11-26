#!/usr/bin/env python3
"""paused-sessions — discover and resume paused Claude sessions under the current directory."""
import argparse
import curses
import json
import locale
import os
import re
import shutil
import subprocess
import sys
import textwrap
import time
from dataclasses import asdict, dataclass

_NAME_RE = re.compile(r"^I'm resuming (.+?)\.", re.MULTILINE)


def _field(text, marker):
    """Return the text after the first line beginning with `marker`, else None."""
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith(marker):
            return stripped[len(marker):].strip() or None
    return None


def parse_resume_prompt(text):
    """Extract project name + resume point + first question from RESUME-PROMPT.md."""
    m = _NAME_RE.search(text)
    return {
        "name": m.group(1).strip() if m else None,
        "resume_point": _field(text, "**Resume point:**"),
        "first_question": _field(text, "**First question to ask me:**"),
    }


def parse_status(text):
    """Return the value of the ROADMAP `**Status:**` line, or None."""
    return _field(text, "**Status:**")


def parse_flags(text):
    """Return non-blank, non-comment lines from RESUME-FLAGS.md."""
    flags = []
    for line in text.splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        flags.append(s)
    return flags


@dataclass
class Session:
    path: str
    mtime: float
    is_worktree: bool
    label: str
    resume_point: "str | None"
    first_question: "str | None"
    status: "str | None"
    flags: list
    parse_ok: bool = True
    native_count: int = 0
    native_mtime: float = 0.0


def is_worktree_path(path):
    return "/.claude/worktrees/" in path


def render_label(dirpath, name):
    base = os.path.basename(os.path.normpath(dirpath))
    if is_worktree_path(dirpath):
        repo_part = dirpath.split("/.claude/worktrees/")[0]
        repo = os.path.basename(os.path.normpath(repo_part))
        return f"{repo} › {base}"
    return name or base


def _read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


CLAUDE_PROJECTS_DIR = os.path.expanduser("~/.claude/projects")
# Anthropic's prompt cache default TTL is 5 minutes (an extended 1-hour cache
# option also exists). We treat a session as "likely still cached" when its
# transcript was written within this window — a purely time-based heuristic.
_CACHE_TTL_SECONDS = 5 * 60


def _encode_project_dir(path):
    """Encode an absolute dir the way Claude Code names ~/.claude/projects/<dir>."""
    return re.sub(r"[/.]", "-", path)


def native_session_info(path, projects_dir=CLAUDE_PROJECTS_DIR):
    """(count, last_mtime) of Claude Code transcripts recorded for `path`'s dir.

    Claude Code stores each session as
    ~/.claude/projects/<encoded-cwd>/<uuid>.jsonl. Returns (0, 0.0) when there
    is no matching project folder (or it can't be read).
    """
    d = os.path.join(projects_dir, _encode_project_dir(os.path.abspath(path)))
    try:
        files = [f for f in os.listdir(d) if f.endswith(".jsonl")]
    except OSError:
        return (0, 0.0)
    last = 0.0
    for f in files:
        try:
            last = max(last, os.stat(os.path.join(d, f)).st_mtime)
        except OSError:
            pass
    return (len(files), last)


def build_session(dirpath):
    rp = os.path.join(dirpath, "RESUME-PROMPT.md")
    try:
        mtime = os.stat(rp).st_mtime
    except OSError:
        mtime = 0.0
    try:
        parsed = parse_resume_prompt(_read(rp))
        parse_ok = True
    except (OSError, UnicodeDecodeError):
        parsed = {"name": None, "resume_point": None, "first_question": None}
        parse_ok = False

    status = None
    roadmap = os.path.join(dirpath, "docs", "ROADMAP.md")
    if os.path.isfile(roadmap):
        try:
            status = parse_status(_read(roadmap))
        except (OSError, UnicodeDecodeError):
            status = None

    flags = []
    flags_path = os.path.join(dirpath, "RESUME-FLAGS.md")
    if os.path.isfile(flags_path):
        try:
            flags = parse_flags(_read(flags_path))
        except (OSError, UnicodeDecodeError):
            flags = []

    n_count, n_mtime = native_session_info(dirpath)
    return Session(
        path=dirpath,
        mtime=mtime,
        is_worktree=is_worktree_path(dirpath),
        label=render_label(dirpath, parsed.get("name")),
        resume_point=parsed.get("resume_point"),
        first_question=parsed.get("first_question"),
        status=status,
        flags=flags,
        parse_ok=parse_ok,
        native_count=n_count,
        native_mtime=n_mtime,
    )


PRUNE_DIRS = {
    "node_modules", ".git", ".venv", "venv", "__pycache__", "dist", "build",
    "target", ".next", ".mypy_cache", ".pytest_cache", ".tox", ".gradle", "vendor",
}


def iter_paused_dirs(roots):
    for root in roots:
        if not os.path.isdir(root):
            print(f"paused-sessions: root not found, skipping: {root}", file=sys.stderr)
            continue
        for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
            dirnames[:] = [d for d in dirnames if d not in PRUNE_DIRS]
            if "RESUME-PROMPT.md" in filenames:
                yield dirpath


def scan(roots):
    sessions = [build_session(d) for d in iter_paused_dirs(roots)]
    sessions.sort(key=lambda s: s.mtime, reverse=True)
    return sessions


# --- BIOS-style palette + coloring ---------------------------------------
# 256-color roles.
FG_PRIMARY = 231     # near-white — labels, preview values
FG_ACCENT = 51       # cyan — prompt, pointer, legend keys, preview key column
FG_SECONDARY = 245   # grey — age, status, paths
FG_ACCENT2 = 214     # amber — worktree glyph, flags, (unparseable)
FG_BORDER = 27       # blue — borders + preview divider
BG_FIELD = 17        # navy — fzf field background
BG_SEL = 24          # dark cyan — selected-row bar (readable under --ansi text)
FG_WARM = 41         # green — a live/warm native session

C_PRIMARY = [38, 5, FG_PRIMARY]
C_ACCENT = [38, 5, FG_ACCENT]
C_SECONDARY = [38, 5, FG_SECONDARY]
C_ACCENT2 = [38, 5, FG_ACCENT2]
C_BORDER = [38, 5, FG_BORDER]
C_TITLE = [1, 38, 5, FG_PRIMARY]
C_WARM = [1, 38, 5, FG_WARM]

WORKTREE_GLYPH = "⎇"

_LABEL_W = 26
_AGE_W = 8
_PV_KEY_W = 9
_PV_MARKER = "▸ "
_PV_WIDTH_DEFAULT = 56


def use_color(stream=None):
    """True when ANSI color should be emitted (respects NO_COLOR + TTY)."""
    if os.environ.get("NO_COLOR") is not None:
        return False
    stream = sys.stdout if stream is None else stream
    try:
        return bool(stream.isatty())
    except (AttributeError, ValueError):
        return False


def paint(text, codes, enabled=True):
    """Wrap `text` in the ANSI SGR `codes` when enabled, else return it plain."""
    if not enabled or not codes:
        return text
    return "\x1b[" + ";".join(str(c) for c in codes) + "m" + text + "\x1b[0m"


def _clip(s, width):
    return s if len(s) <= width else s[:width - 1] + "…"


def header_legend():
    """Glyph + keybinding legend shown in the selector footer."""
    return (f"● on disk   ◉ cached   {WORKTREE_GLYPH} worktree   │   "
            "↑↓ move   / search   ↵ resume   y copy   o reveal   q quit")


def human_age(mtime, now):
    delta = max(0.0, now - mtime)
    if delta >= 86400:
        return f"{int(delta // 86400)}d ago"
    if delta >= 3600:
        return f"{int(delta // 3600)}h ago"
    if delta >= 60:
        return f"{int(delta // 60)}m ago"
    return "just now"


def _in_cache(session, now):
    """Indicator #2 (heuristic): True when the API prompt cache is likely still
    warm — i.e. the transcript was written within the cache TTL. Time-based only."""
    return session.native_count > 0 and (now - session.native_mtime) < _CACHE_TTL_SECONDS


def _transcript_summary(session, now):
    """Indicator #1: is the session transcript on disk?"""
    if not session.native_count:
        return "none"
    n = session.native_count
    return (f"{n} session{'' if n == 1 else 's'} "
            f"· last active {human_age(session.native_mtime, now)}")


def _cache_summary(session, now):
    """Indicator #2: is it likely still in the API prompt cache?"""
    if not session.native_count:
        return "unknown (no transcript)"
    if _in_cache(session, now):
        return f"warm — active {human_age(session.native_mtime, now)} (5m TTL)"
    return f"cold — last active {human_age(session.native_mtime, now)}"


def row_cells(session, now, label_w=_LABEL_W):
    """Padded plain cells for one list row: (glyph, label, age).

    `label_w` lets the caller widen the name column to the available width.
    Status is intentionally not in the list row — it lives in the preview.
    """
    glyph = WORKTREE_GLYPH if session.is_worktree else " "
    label = _clip(session.label, label_w).ljust(label_w)
    age = human_age(session.mtime, now).ljust(_AGE_W)
    return (glyph, label, age)


def _kv_lines(key, value, role, width, wrap):
    """Preview line(s) for one field.

    The field name is a bold, uppercase, marker-prefixed key (`▸ STATUS`) so it
    stands out from its value. Scalar fields render inline (`▸ KEY  value`);
    long fields put the key on its own line with the value wrapped to the full
    pane width below.
    """
    label = _PV_MARKER + key.upper()
    if not wrap:
        keycol = label.ljust(_PV_KEY_W + len(_PV_MARKER))
        body_w = max(8, width - len(keycol))
        return [[(keycol, "key"), (_clip(value, body_w), role)]]
    out = [[(label, "key")]]
    for chunk in textwrap.wrap(value, max(8, width)) or [""]:
        out.append([(chunk, role)])
    return out


def preview_lines(session, now, width=_PV_WIDTH_DEFAULT):
    """Structured preview: list of lines, each a list of (text, role) segments,
    already wrapped to `width`.

    Shared source of truth for both the ANSI `render_preview` and the curses
    preview pane, so they can never drift. Long free-text fields (resume,
    status, question) wrap to full width; status and question sit at the bottom.
    Each long-form field is separated by a blank line for legibility.
    """
    lines = [
        [(_clip(session.label, width), "title")],
        [("─" * max(1, min(width, 72)), "border")],
    ]
    if not session.parse_ok:
        lines.append([("(unparseable RESUME-PROMPT.md)", "accent2")])
        return lines

    blank = [("", "primary")]
    lines += _kv_lines("path", session.path, "secondary", width, wrap=False)
    lines += _kv_lines("paused", human_age(session.mtime, now), "secondary", width, wrap=False)
    lines += _kv_lines("disk", _transcript_summary(session, now),
                       "secondary", width, wrap=False)
    lines += _kv_lines("cache", _cache_summary(session, now),
                       "warm" if _in_cache(session, now) else "secondary", width, wrap=False)
    lines.append(blank)
    lines += _kv_lines("resume", session.resume_point or "—", "primary", width, wrap=True)
    if session.flags:
        lines.append(blank)
        lines += _kv_lines("flags", " ".join(session.flags), "accent2", width, wrap=True)
    lines.append(blank)
    lines += _kv_lines("status", session.status or "—", "primary", width, wrap=True)
    lines.append(blank)
    lines += _kv_lines("question", session.first_question or "—", "primary", width, wrap=True)
    return lines


_ROLE_CODES = {
    "title": C_TITLE, "border": C_BORDER, "key": [1, 38, 5, FG_ACCENT],
    "primary": C_PRIMARY, "secondary": C_SECONDARY, "accent2": C_ACCENT2,
    "accent": C_ACCENT, "warm": C_WARM,
}


def render_preview(session, now, color=None, width=None):
    """The preview block as an ANSI string (used by the `--preview` command)."""
    if color is None:
        color = use_color()
    if width is None:
        width = shutil.get_terminal_size((80, 24)).columns
    out = []
    for segs in preview_lines(session, now, width):
        out.append("".join(
            paint(text, _ROLE_CODES.get(role), enabled=color) for text, role in segs))
    return "\n".join(out)


def resume_plan(session):
    return (session.path, ["claude-resume"])


def resume(session):
    cwd, argv = resume_plan(session)
    if shutil.which(argv[0]) is None:
        print(f"paused-sessions: '{argv[0]}' not on PATH. cd here and resume manually:\n  {cwd}",
              file=sys.stderr)
        return
    os.chdir(cwd)
    os.execvp(argv[0], argv)


def copy_path(path):
    for tool in (["pbcopy"], ["xclip", "-selection", "clipboard"]):
        if shutil.which(tool[0]):
            try:
                subprocess.run(tool, input=path.encode(), check=True)
                print(f"Copied path: {path}")
                return
            except subprocess.CalledProcessError:
                pass
    print(path)


def reveal(path):
    if shutil.which("open"):
        subprocess.run(["open", "-R", path])
    elif shutil.which("xdg-open"):
        subprocess.run(["xdg-open", path])
    else:
        print(f"paused-sessions: no reveal tool; path:\n  {path}", file=sys.stderr)


def resolve_roots(cli_roots, env_value, default="."):
    if cli_roots:
        raw = cli_roots
    elif env_value:
        raw = env_value.split(":")
    else:
        raw = [default]
    return [os.path.abspath(os.path.expanduser(p)) for p in raw if p]


def filter_sessions(sessions, query):
    """Case-insensitive AND-of-terms match over label + status + path."""
    q = query.strip().lower()
    if not q:
        return list(sessions)
    terms = q.split()
    out = []
    for s in sessions:
        hay = f"{s.label} {s.status or ''} {s.path}".lower()
        if all(t in hay for t in terms):
            out.append(s)
    return out


class SelectorState:
    """Pure navigation + search state for the interactive selector."""

    def __init__(self, sessions):
        self.sessions = list(sessions)
        self.query = ""
        self.searching = False
        self.cursor = 0

    def filtered(self):
        return filter_sessions(self.sessions, self.query)

    def _clamp(self):
        n = len(self.filtered())
        self.cursor = 0 if n == 0 else max(0, min(self.cursor, n - 1))

    def move(self, delta):
        self.cursor += delta
        self._clamp()

    def to_start(self):
        self.cursor = 0

    def to_end(self):
        self.cursor = max(0, len(self.filtered()) - 1)

    def set_query(self, q):
        self.query = q
        self.cursor = 0

    def type_char(self, ch):
        self.query += ch
        self.cursor = 0

    def backspace(self):
        self.query = self.query[:-1]
        self.cursor = 0

    def current(self):
        f = self.filtered()
        return f[self.cursor] if f else None


_STEP_CONTINUE = object()
_PAGE = 10


def step(state, token):
    """Advance selector state for one input token (pure, curses-free).

    `token` is ('key', name) for special keys or ('char', ch) for text.
    Returns _STEP_CONTINUE to keep looping, None to quit, or a (key, session)
    dispatch tuple ('' = resume, 'ctrl-y' = copy, 'ctrl-o' = reveal).
    """
    kind, val = token
    if kind == "key":
        if val == "interrupt":
            return None
        if val == "up":
            state.move(-1)
        elif val == "down":
            state.move(1)
        elif val == "pgup":
            state.move(-_PAGE)
        elif val == "pgdn":
            state.move(_PAGE)
        elif val == "home":
            state.to_start()
        elif val == "end":
            state.to_end()
        elif val == "backspace":
            if state.searching:
                state.backspace()
        elif val == "enter":
            cur = state.current()
            return ("", cur) if cur else _STEP_CONTINUE
        elif val == "esc":
            if state.searching:
                state.searching = False
                state.set_query("")
            else:
                return None
        return _STEP_CONTINUE

    ch = val  # kind == "char"
    if state.searching:
        state.type_char(ch)
        return _STEP_CONTINUE
    if ch == "/":
        state.searching = True
    elif ch == "j":
        state.move(1)
    elif ch == "k":
        state.move(-1)
    elif ch == "g":
        state.to_start()
    elif ch == "G":
        state.to_end()
    elif ch == "q":
        return None
    elif ch == "y":
        cur = state.current()
        return ("ctrl-y", cur) if cur else _STEP_CONTINUE
    elif ch == "o":
        cur = state.current()
        return ("ctrl-o", cur) if cur else _STEP_CONTINUE
    return _STEP_CONTINUE


# --- curses front-end (thin I/O shell over the pure logic above) ----------
(PAIR_FIELD, PAIR_TITLE, PAIR_ACCENT, PAIR_PRIMARY,
 PAIR_SECONDARY, PAIR_ACCENT2, PAIR_BORDER, PAIR_SEL, PAIR_WARM) = range(1, 10)

_ROLE_PAIR = {
    "title": PAIR_TITLE, "accent": PAIR_ACCENT, "key": PAIR_ACCENT,
    "primary": PAIR_PRIMARY, "secondary": PAIR_SECONDARY,
    "accent2": PAIR_ACCENT2, "border": PAIR_BORDER, "warm": PAIR_WARM,
}

_KEYMAP = {
    curses.KEY_UP: ("key", "up"), curses.KEY_DOWN: ("key", "down"),
    curses.KEY_PPAGE: ("key", "pgup"), curses.KEY_NPAGE: ("key", "pgdn"),
    curses.KEY_HOME: ("key", "home"), curses.KEY_END: ("key", "end"),
    curses.KEY_ENTER: ("key", "enter"),
    curses.KEY_BACKSPACE: ("key", "backspace"),
    127: ("key", "backspace"), 8: ("key", "backspace"),
}


def _tokenize(ch):
    """Normalize a key from get_wch (str/int) or getch (int) into a token."""
    if ch is None:
        return None
    if isinstance(ch, int):
        if ch == 3:  # Ctrl-C delivered as a byte (cbreak with ISIG off)
            return ("key", "interrupt")
        if ch in _KEYMAP:
            return _KEYMAP[ch]
        if ch in (10, 13):
            return ("key", "enter")
        if ch == 27:
            return ("key", "esc")
        if ch == 9:
            return None
        if 32 <= ch < 256:
            return ("char", chr(ch))
        return None
    if ch == "\x03":
        return ("key", "interrupt")
    if ch in ("\n", "\r"):
        return ("key", "enter")
    if ch == "\x1b":
        return ("key", "esc")
    if ch in ("\x7f", "\b"):
        return ("key", "backspace")
    if ch == "\t":
        return None
    return ("char", ch)


def _read_key(stdscr):
    """Read one key, tolerating curses builds that lack get_wch (narrow ncurses)."""
    getter = getattr(stdscr, "get_wch", None)
    try:
        return getter() if getter is not None else stdscr.getch()
    except curses.error:
        return None


def _init_colors():
    if os.environ.get("NO_COLOR") is not None or not curses.has_colors():
        return False
    curses.start_color()
    if curses.COLORS < 256:
        return False
    curses.init_pair(PAIR_FIELD, FG_PRIMARY, BG_FIELD)
    curses.init_pair(PAIR_TITLE, FG_PRIMARY, BG_FIELD)
    curses.init_pair(PAIR_ACCENT, FG_ACCENT, BG_FIELD)
    curses.init_pair(PAIR_PRIMARY, FG_PRIMARY, BG_FIELD)
    curses.init_pair(PAIR_SECONDARY, FG_SECONDARY, BG_FIELD)
    curses.init_pair(PAIR_ACCENT2, FG_ACCENT2, BG_FIELD)
    curses.init_pair(PAIR_BORDER, FG_BORDER, BG_FIELD)
    curses.init_pair(PAIR_SEL, FG_PRIMARY, BG_SEL)
    curses.init_pair(PAIR_WARM, FG_WARM, BG_FIELD)
    return True


def _role_attr(role, colors_on, selected=False):
    if not colors_on:
        attr = curses.A_REVERSE if selected else curses.A_NORMAL
    elif selected:
        attr = curses.color_pair(PAIR_SEL)
    else:
        attr = curses.color_pair(_ROLE_PAIR.get(role, PAIR_PRIMARY))
    if role in ("title", "key", "warm"):
        attr |= curses.A_BOLD
    return attr


def _addstr(win, y, x, text, attr=0):
    try:
        win.addstr(y, x, text, attr)
    except curses.error:
        pass


def _addseg(win, y, x, text, role, colors_on):
    _addstr(win, y, x, text, _role_attr(role, colors_on))
    return x + len(text)


def _scroll_offset(cursor, height, total):
    if total <= height or height <= 0:
        return 0
    return max(0, min(cursor - height // 2, total - height))


def _draw_row(win, y, x, width, session, now, selected, colors_on):
    # pointer(2) + disk(1)+cache(1) + sep(1) + glyph+space(2) + label+space(label_w+1) + age(_AGE_W)
    label_w = max(10, width - 8 - _AGE_W)
    glyph, label, age = row_cells(session, now, label_w)
    disk = "●" if session.native_count else " "      # #1 transcript on disk
    cache = "◉" if _in_cache(session, now) else " "   # #2 likely in prompt cache
    if selected:
        text = f"▶ {disk}{cache} {glyph} {label} {age}"
        _addstr(win, y, x, text.ljust(width)[:width],
                _role_attr(None, colors_on, selected=True))
        return
    cx = _addseg(win, y, x, "  ", "primary", colors_on)
    cx = _addseg(win, y, cx, disk, "secondary", colors_on)
    cx = _addseg(win, y, cx, cache, "warm", colors_on)
    cx = _addseg(win, y, cx, " ", "primary", colors_on)
    cx = _addseg(win, y, cx, glyph + " ", "accent2", colors_on)
    cx = _addseg(win, y, cx, label + " ", "primary", colors_on)
    _addseg(win, y, cx, age, "secondary", colors_on)


def _draw_preview(win, top, x, width, height, session, now, colors_on):
    for i, segs in enumerate(preview_lines(session, now, width)):
        if i >= height:
            break
        cx = x
        for text, role in segs:
            avail = width - (cx - x)
            if avail <= 0:
                break
            cx = _addseg(win, top + i, cx, text[:avail], role, colors_on)


def _footer_text(state):
    if state.searching:
        return f"search: {state.query}▏    (Esc cancel · ↵ resume)"
    return header_legend()


def _draw(stdscr, state, now, colors_on):
    stdscr.erase()
    rows, cols = stdscr.getmaxyx()
    if rows < 3 or cols < 20:
        _addstr(stdscr, 0, 0, "terminal too small", _role_attr("primary", colors_on))
        stdscr.refresh()
        return
    _addstr(stdscr, 0, 0, " Paused Sessions ".ljust(cols)[:cols],
            _role_attr("title", colors_on))
    filtered = state.filtered()
    top, body_h = 1, rows - 2
    show_preview = cols >= 80 and bool(filtered)
    list_w = min(cols - 40, cols // 2) if show_preview else cols
    list_w = max(24, list_w)
    off = _scroll_offset(state.cursor, body_h, len(filtered))
    for i in range(body_h):
        idx = off + i
        if idx >= len(filtered):
            break
        _draw_row(stdscr, top + i, 0, list_w, filtered[idx], now,
                  idx == state.cursor, colors_on)
    if not filtered:
        _addstr(stdscr, top, 2, "no matches", _role_attr("secondary", colors_on))
    if show_preview:
        for y in range(top, top + body_h):
            _addstr(stdscr, y, list_w + 1, "│", _role_attr("border", colors_on))
        cur = state.current()
        if cur:
            _draw_preview(stdscr, top, list_w + 3, cols - (list_w + 3),
                          body_h, cur, now, colors_on)
    _addstr(stdscr, rows - 1, 0, _footer_text(state).ljust(cols)[:cols],
            _role_attr("accent", colors_on))
    stdscr.refresh()


def _selector_loop(stdscr, sessions, now):
    try:
        curses.curs_set(0)
    except curses.error:
        pass  # some terminals can't hide the cursor — not fatal
    stdscr.keypad(True)
    colors_on = _init_colors()
    if colors_on:
        stdscr.bkgd(" ", curses.color_pair(PAIR_FIELD))
    state = SelectorState(sessions)
    while True:
        _draw(stdscr, state, now, colors_on)
        try:
            token = _tokenize(_read_key(stdscr))
        except KeyboardInterrupt:
            return None
        if token is None:
            continue
        result = step(state, token)
        if result is _STEP_CONTINUE:
            continue
        return result


def run_selector(sessions, now):
    """Interactive curses selector. Returns (key, session) or None."""
    try:
        locale.setlocale(locale.LC_ALL, "")
    except locale.Error:
        pass
    try:
        return curses.wrapper(_selector_loop, sessions, now)
    except KeyboardInterrupt:
        return None


def dispatch(key, session):
    if key == "ctrl-y":
        copy_path(session.path)
    elif key == "ctrl-o":
        reveal(session.path)
    else:
        resume(session)


def main(argv=None):
    parser = argparse.ArgumentParser(
        prog="paused-sessions",
        description="Discover and resume paused Claude sessions under the current directory "
                    "(override with --root or $PAUSED_SESSIONS_ROOTS).")
    parser.add_argument("--root", action="append",
                        help="Scan root (repeatable). Default: current directory, "
                             "or $PAUSED_SESSIONS_ROOTS.")
    parser.add_argument("--preview", metavar="PATH", help=argparse.SUPPRESS)
    parser.add_argument("--list", action="store_true", help="Print a plain sorted list and exit.")
    parser.add_argument("--json", action="store_true", help="Print sessions as JSON and exit.")
    args = parser.parse_args(argv)
    now = time.time()

    if args.preview:
        print(render_preview(build_session(args.preview), now))
        return 0

    roots = resolve_roots(args.root, os.environ.get("PAUSED_SESSIONS_ROOTS"))
    sessions = scan(roots)

    if args.json:
        print(json.dumps([asdict(s) for s in sessions], indent=2))
        return 0
    if args.list:
        for s in sessions:
            print(f"{human_age(s.mtime, now)}\t{s.label}\t{s.path}")
        return 0
    if not sessions:
        print(f"No paused sessions under: {', '.join(roots)}")
        return 0

    if not sys.stdout.isatty():
        # No interactive TUI possible when piped — emit the plain list instead.
        for s in sessions:
            print(f"{human_age(s.mtime, now)}\t{s.label}\t{s.path}")
        return 0
    try:
        result = run_selector(sessions, now)
    except KeyboardInterrupt:
        print()
        return 130
    if result is not None:
        dispatch(*result)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
