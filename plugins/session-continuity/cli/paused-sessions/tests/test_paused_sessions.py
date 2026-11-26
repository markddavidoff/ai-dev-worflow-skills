import paused_sessions as ps


def test_parse_resume_prompt_full():
    text = (
        "I'm resuming My Cool Project. Read these files first, in order:\n"
        "1. `docs/ROADMAP.md` — stuff\n\n"
        "**Resume point:** Phase 2, task 4 — wiring the parser\n\n"
        "**First question to ask me:** Should we cache the scan?\n"
    )
    parsed = ps.parse_resume_prompt(text)
    assert parsed["name"] == "My Cool Project"
    assert parsed["resume_point"] == "Phase 2, task 4 — wiring the parser"
    assert parsed["first_question"] == "Should we cache the scan?"


def test_parse_resume_prompt_missing_markers():
    parsed = ps.parse_resume_prompt("I'm resuming Bare Project.\n")
    assert parsed["name"] == "Bare Project"
    assert parsed["resume_point"] is None
    assert parsed["first_question"] is None


def test_parse_status():
    roadmap = "# X — Roadmap\n\n**Status:** Paused 2026-07-24 — mid parser\n**Owner:** Test\n"
    assert ps.parse_status(roadmap) == "Paused 2026-07-24 — mid parser"


def test_parse_status_absent():
    assert ps.parse_status("# X — Roadmap\nno status here\n") is None


def test_parse_flags_skips_comments_and_blanks():
    text = "# Session flags\n--enable-auto-mode\n\n--model claude-opus-4-8\n"
    assert ps.parse_flags(text) == ["--enable-auto-mode", "--model claude-opus-4-8"]


import os


def test_build_session_full(tmp_path, pause_factory):
    d = pause_factory(str(tmp_path / "proj"), "Proj One",
                      resume_point="RP here", first_question="FQ here",
                      status="Paused 2026-07-24 — reason",
                      flags=["--enable-auto-mode", "--model claude-opus-4-8"])
    s = ps.build_session(d)
    assert s.path == d
    assert s.parse_ok is True
    assert s.is_worktree is False
    assert s.label == "Proj One"
    assert s.resume_point == "RP here"
    assert s.first_question == "FQ here"
    assert s.status == "Paused 2026-07-24 — reason"
    assert s.flags == ["--enable-auto-mode", "--model claude-opus-4-8"]
    assert s.mtime > 0


def test_build_session_worktree_label(tmp_path, pause_factory):
    wt = os.path.join(str(tmp_path), "myrepo", ".claude", "worktrees", "feat-x")
    pause_factory(wt, "Feature X", resume_point="RP", first_question="FQ")
    s = ps.build_session(wt)
    assert s.is_worktree is True
    assert s.label == "myrepo › feat-x"


def test_build_session_unreadable_is_defensive(tmp_path):
    # RESUME-PROMPT.md as a *directory* forces the read to raise; scan must survive.
    d = tmp_path / "broken"
    (d / "RESUME-PROMPT.md").mkdir(parents=True)
    s = ps.build_session(str(d))
    assert s.parse_ok is False
    assert s.label == "broken"
    assert s.resume_point is None


def test_scan_finds_repos_and_worktrees_prunes_junk(tmp_path, pause_factory):
    root = tmp_path / "work"
    # plain paused repo
    pause_factory(str(root / "repoA"), "A", resume_point="rp", first_question="fq")
    # paused in-repo worktree (must be found — .claude is not pruned)
    pause_factory(str(root / "repoB" / ".claude" / "worktrees" / "feat"),
                  "B feat", resume_point="rp", first_question="fq")
    # un-paused repo (no RESUME-PROMPT.md → excluded)
    os.makedirs(str(root / "repoC"))
    (root / "repoC" / "README.md").write_text("nope")
    # decoy inside node_modules (must be pruned, not matched)
    pause_factory(str(root / "repoA" / "node_modules" / "pkg"),
                  "decoy", resume_point="rp", first_question="fq")

    dirs = set(ps.iter_paused_dirs([str(root)]))
    assert str(root / "repoA") in dirs
    assert str(root / "repoB" / ".claude" / "worktrees" / "feat") in dirs
    assert not any("node_modules" in d for d in dirs)
    assert str(root / "repoC") not in dirs


def test_scan_sorts_by_mtime_desc(tmp_path, pause_factory):
    root = tmp_path / "work"
    old = pause_factory(str(root / "old"), "old", resume_point="rp", first_question="fq")
    new = pause_factory(str(root / "new"), "new", resume_point="rp", first_question="fq")
    os.utime(os.path.join(old, "RESUME-PROMPT.md"), (1000, 1000))
    os.utime(os.path.join(new, "RESUME-PROMPT.md"), (2000, 2000))
    sessions = ps.scan([str(root)])
    assert [s.path for s in sessions] == [new, old]


def test_scan_skips_missing_root(tmp_path, capsys):
    assert ps.scan([str(tmp_path / "does-not-exist")]) == []
    assert "not found" in capsys.readouterr().err


def _session(**kw):
    base = dict(path="/p", mtime=0.0, is_worktree=False, label="Lbl",
                resume_point="RP", first_question="FQ", status="Paused x",
                flags=[], parse_ok=True)
    base.update(kw)
    return ps.Session(**base)


def test_human_age():
    assert ps.human_age(1000.0, 1000.0) == "just now"
    assert ps.human_age(0.0, 120.0) == "2m ago"
    assert ps.human_age(0.0, 7200.0) == "2h ago"
    assert ps.human_age(0.0, 3 * 86400.0) == "3d ago"


def test_render_preview_full_and_unparseable():
    out = ps.render_preview(_session(flags=["--model x"]), now=0.0)
    assert "Lbl" in out and "RP" in out and "FQ" in out and "--model x" in out
    bad = ps.render_preview(_session(parse_ok=False), now=0.0)
    assert "unparseable" in bad


import json


def test_resolve_roots_precedence(monkeypatch):
    assert ps.resolve_roots(["/a", "/b"], "/env") == [os.path.abspath("/a"), os.path.abspath("/b")]
    assert ps.resolve_roots(None, "/x:/y") == [os.path.abspath("/x"), os.path.abspath("/y")]
    cwd = os.path.abspath(".")
    assert ps.resolve_roots(None, None) == [cwd]


def test_main_json_lists_sessions(tmp_path, pause_factory, capsys):
    root = tmp_path / "work"
    pause_factory(str(root / "proj"), "Proj", resume_point="rp", first_question="fq")
    rc = ps.main(["--root", str(root), "--json"])
    assert rc == 0
    data = json.loads(capsys.readouterr().out)
    assert len(data) == 1 and data[0]["label"] == "Proj"


def test_main_list_and_preview(tmp_path, pause_factory, capsys):
    d = pause_factory(str(tmp_path / "work" / "proj"), "Proj",
                      resume_point="RP line", first_question="fq")
    ps.main(["--root", str(tmp_path / "work"), "--list"])
    assert "Proj" in capsys.readouterr().out
    ps.main(["--preview", d])
    assert "RP line" in capsys.readouterr().out


def test_main_no_sessions(tmp_path, capsys):
    rc = ps.main(["--root", str(tmp_path / "empty"), "--list"])
    assert rc == 0


def test_resume_plan():
    cwd, argv = ps.resume_plan(_session(path="/work/proj"))
    assert cwd == "/work/proj"
    assert argv == ["claude-resume"]


def test_resume_warns_when_missing(monkeypatch, capsys):
    monkeypatch.setattr(ps.shutil, "which", lambda _n: None)
    ps.resume(_session(path="/work/proj"))  # must NOT raise / must not exec
    assert "/work/proj" in capsys.readouterr().err


def test_copy_path_fallback_prints(monkeypatch, capsys):
    monkeypatch.setattr(ps.shutil, "which", lambda _n: None)
    ps.copy_path("/some/path")
    assert "/some/path" in capsys.readouterr().out


def test_reveal_fallback_prints(monkeypatch, capsys):
    monkeypatch.setattr(ps.shutil, "which", lambda _n: None)
    ps.reveal("/some/path")
    assert "/some/path" in capsys.readouterr().err


def test_dispatch_routes(monkeypatch):
    calls = []
    monkeypatch.setattr(ps, "resume", lambda s: calls.append(("resume", s.path)))
    monkeypatch.setattr(ps, "copy_path", lambda p: calls.append(("copy", p)))
    monkeypatch.setattr(ps, "reveal", lambda p: calls.append(("reveal", p)))
    s = _session(path="/p")
    ps.dispatch("", s)
    ps.dispatch("ctrl-y", s)
    ps.dispatch("ctrl-o", s)
    assert calls == [("resume", "/p"), ("copy", "/p"), ("reveal", "/p")]


# ----- UI: color + native curses selector --------------------------------

class _FakeStream:
    def __init__(self, tty):
        self._tty = tty

    def isatty(self):
        return self._tty


def test_use_color_no_color_env(monkeypatch):
    monkeypatch.setenv("NO_COLOR", "1")
    assert ps.use_color(_FakeStream(True)) is False


def test_use_color_non_tty(monkeypatch):
    monkeypatch.delenv("NO_COLOR", raising=False)
    assert ps.use_color(_FakeStream(False)) is False


def test_use_color_tty(monkeypatch):
    monkeypatch.delenv("NO_COLOR", raising=False)
    assert ps.use_color(_FakeStream(True)) is True


def test_paint_disabled_is_plain():
    assert ps.paint("hi", [38, 5, 231], enabled=False) == "hi"
    assert "\x1b" not in ps.paint("hi", [38, 5, 231], enabled=False)


def test_paint_enabled_wraps():
    out = ps.paint("hi", [38, 5, 231], enabled=True)
    assert out.startswith("\x1b[38;5;231m")
    assert out.endswith("\x1b[0m")
    assert "hi" in out


def test_render_label_worktree_uses_branch_separator(tmp_path):
    wt = os.path.join(str(tmp_path), "myrepo", ".claude", "worktrees", "feat-x")
    assert ps.render_label(wt, None) == "myrepo › feat-x"


def test_header_legend_has_glyph_and_keys():
    leg = ps.header_legend()
    assert ps.WORKTREE_GLYPH in leg
    assert "search" in leg and "resume" in leg
    assert "disk" in leg and "cached" in leg   # both indicators legended


def test_row_cells_no_status_and_widening():
    g, label, age = ps.row_cells(
        _session(is_worktree=True, label="repo › x", status="should-not-appear"), now=0.0)
    assert g == ps.WORKTREE_GLYPH
    assert len(label) == ps._LABEL_W and len(age) == ps._AGE_W
    assert "should-not-appear" not in g + label + age  # status is NOT in the list row
    g2, _, _ = ps.row_cells(_session(is_worktree=False), now=0.0)
    assert g2 == " "
    _g, wide, _a = ps.row_cells(_session(label="short"), now=0.0, label_w=40)
    assert len(wide) == 40                              # name column widens on request


def test_render_preview_color_and_plain():
    s = _session(label="Lbl", resume_point="RP", first_question="FQ", flags=["--model x"])
    plain = ps.render_preview(s, now=0.0, color=False)
    assert "Lbl" in plain and "RP" in plain and "FQ" in plain and "--model x" in plain
    assert "\x1b" not in plain
    colored = ps.render_preview(s, now=0.0, color=True)
    assert "\x1b" in colored and "Lbl" in colored
    bad = ps.render_preview(_session(parse_ok=False), now=0.0, color=False)
    assert "unparseable" in bad


def test_preview_lines_structure():
    lines = ps.preview_lines(_session(label="L", flags=["--f"]), now=0.0)
    assert lines[0] == [("L", "title")]
    roles = {role for line in lines for _text, role in line}
    assert "key" in roles and "accent2" in roles  # kv key column + flags line


def _preview_keys(lines):
    keys = []
    for line in lines:
        seg = line[0]
        if seg[1] == "key":
            k = seg[0].replace(ps._PV_MARKER.strip(), "").strip().lower()
            if k and k not in keys:
                keys.append(k)
    return keys


def test_preview_status_and_question_at_bottom():
    keys = _preview_keys(ps.preview_lines(_session(), now=0.0, width=60))
    assert keys[-2:] == ["status", "question"]           # both at the bottom
    assert keys.index("status") > keys.index("resume")   # below resume


def test_preview_keys_are_bold_uppercase_and_marked():
    lines = ps.preview_lines(_session(), now=0.0, width=60)
    key_texts = [line[0][0] for line in lines if line[0][1] == "key"]
    assert key_texts and all(t.startswith(ps._PV_MARKER) for t in key_texts)  # marker on every key
    assert any("STATUS" in t for t in key_texts)         # field names uppercased
    assert ps._ROLE_CODES["key"][0] == 1                 # bold SGR in the ANSI palette


def test_encode_project_dir():
    assert ps._encode_project_dir("/Users/x/work/repo") == "-Users-x-work-repo"
    assert (ps._encode_project_dir("/Users/x/work/r/.claude/worktrees/wt")
            == "-Users-x-work-r--claude-worktrees-wt")


def test_native_session_info(tmp_path):
    projects = tmp_path / "projects"
    sess = "/Users/x/work/proj"
    d = projects / ps._encode_project_dir(os.path.abspath(sess))
    d.mkdir(parents=True)
    (d / "a.jsonl").write_text("{}")
    (d / "b.jsonl").write_text("{}")
    (d / "notes.txt").write_text("ignored")   # non-.jsonl is ignored
    os.utime(str(d / "a.jsonl"), (1000, 1000))
    os.utime(str(d / "b.jsonl"), (2000, 2000))
    count, last = ps.native_session_info(sess, projects_dir=str(projects))
    assert count == 2 and last == 2000
    assert ps.native_session_info("/no/such", projects_dir=str(projects)) == (0, 0.0)


def test_in_cache_and_summaries():
    hot = _session(native_count=2, native_mtime=1000.0)
    assert ps._in_cache(hot, now=1000.0 + 60) is True        # 1 min ago → within 5m TTL
    assert ps._in_cache(hot, now=1000.0 + 600) is False      # 10 min ago → expired
    none = _session(native_count=0, native_mtime=0.0)
    assert ps._in_cache(none, now=1000.0) is False
    # indicator #1: transcript on disk
    assert "2 sessions" in ps._transcript_summary(hot, now=1000.0 + 60)
    assert "1 session" in ps._transcript_summary(_session(native_count=1, native_mtime=1000.0), now=1000.0)
    assert ps._transcript_summary(none, now=1000.0) == "none"
    # indicator #2: prompt cache (time-based)
    assert "warm" in ps._cache_summary(hot, now=1000.0 + 60)
    assert "cold" in ps._cache_summary(hot, now=1000.0 + 600)
    assert "unknown" in ps._cache_summary(none, now=1000.0)


def test_preview_has_transcript_and_cache_fields_and_build_defaults(tmp_path, pause_factory):
    keys = _preview_keys(ps.preview_lines(_session(native_count=2, native_mtime=0.0), now=100.0, width=60))
    assert "disk" in keys and "cache" in keys
    d = pause_factory(str(tmp_path / "proj"), "P", resume_point="rp", first_question="fq")
    s = ps.build_session(d)          # no native project on disk for a tmp path
    assert s.native_count == 0 and s.native_mtime == 0.0


def test_preview_wraps_status_to_full_pane_width():
    long = ("alpha bravo charlie delta echo foxtrot golf hotel " * 8).strip()
    width = 50
    s = _session(status=long, first_question="short question")
    lines = ps.preview_lines(s, now=0.0, width=width)
    texts = ["".join(t for t, _r in line) for line in lines]
    si = next(i for i, line in enumerate(lines)
              if line[0][1] == "key" and "STATUS" in line[0][0])
    body = []
    for line in lines[si + 1:]:
        if line and line[0][0] and line[0][1] == "key":
            break                                # reached the next field's label
        cell = "".join(t for t, _r in line).strip()
        if cell:
            body.append(cell)
    assert len(body) >= 2                         # wrapped into multiple lines
    assert max(len(t) for t in body) > width - ps._PV_KEY_W  # uses full width, not the old inset
    assert all(len(t) <= width for t in body)     # but stays within the pane
    assert "…" not in "".join(texts)              # full text, not truncated


def _sessions(*labels):
    return [_session(path=f"/p/{i}", label=lab, status=None)
            for i, lab in enumerate(labels)]


def test_filter_sessions_terms_and_case():
    ss = _sessions("alpha repo", "beta repo", "gamma")
    assert [s.label for s in ps.filter_sessions(ss, "")] == ["alpha repo", "beta repo", "gamma"]
    assert [s.label for s in ps.filter_sessions(ss, "REPO")] == ["alpha repo", "beta repo"]
    assert [s.label for s in ps.filter_sessions(ss, "beta repo")] == ["beta repo"]
    assert ps.filter_sessions(ss, "zzz") == []


def test_selector_state_move_and_clamp():
    st = ps.SelectorState(_sessions("a", "b", "c"))
    assert st.cursor == 0
    st.move(1)
    assert st.cursor == 1
    st.move(50)
    assert st.cursor == 2       # clamped to last
    st.move(-50)
    assert st.cursor == 0       # clamped to first
    st.to_end()
    assert st.cursor == 2


def test_selector_state_search_filters_and_resets_cursor():
    st = ps.SelectorState(_sessions("alpha", "beta", "betamax"))
    st.move(2)
    assert st.cursor == 2
    st.type_char("b")
    st.type_char("e")           # query "be"
    assert [s.label for s in st.filtered()] == ["beta", "betamax"]
    assert st.cursor == 0        # reset to top on filter change
    st.backspace()
    st.backspace()              # query ""
    assert len(st.filtered()) == 3


def test_step_navigation_moves_cursor():
    st = ps.SelectorState(_sessions("a", "b", "c"))
    assert ps.step(st, ("key", "down")) is ps._STEP_CONTINUE
    assert st.cursor == 1
    ps.step(st, ("char", "j"))
    assert st.cursor == 2        # j = down in nav mode
    ps.step(st, ("char", "k"))
    assert st.cursor == 1        # k = up


def test_step_search_mode_toggle_and_cancel():
    st = ps.SelectorState(_sessions("alpha", "beta"))
    ps.step(st, ("char", "/"))
    assert st.searching is True
    ps.step(st, ("char", "b"))   # typed into query, not treated as a shortcut
    assert st.query == "b"
    assert [s.label for s in st.filtered()] == ["beta"]
    ps.step(st, ("key", "esc"))  # cancel search
    assert st.searching is False and st.query == ""


def test_step_enter_and_actions_return_dispatch():
    st = ps.SelectorState(_sessions("only"))
    assert ps.step(st, ("key", "enter")) == ("", st.sessions[0])
    assert ps.step(st, ("char", "y")) == ("ctrl-y", st.sessions[0])
    assert ps.step(st, ("char", "o")) == ("ctrl-o", st.sessions[0])


def test_step_quit_returns_none():
    st = ps.SelectorState(_sessions("a"))
    assert ps.step(st, ("char", "q")) is None    # q quits in nav mode
    assert ps.step(st, ("key", "esc")) is None   # esc quits in nav mode
    assert ps.step(st, ("key", "interrupt")) is None  # Ctrl-C always quits


def test_step_interrupt_quits_even_while_searching():
    st = ps.SelectorState(_sessions("a"))
    st.searching = True
    assert ps.step(st, ("key", "interrupt")) is None


def test_step_enter_with_no_matches_continues():
    st = ps.SelectorState(_sessions("alpha"))
    st.set_query("zzz")                           # nothing matches
    assert ps.step(st, ("key", "enter")) is ps._STEP_CONTINUE


def test_tokenize_special_and_char_keys():
    # get_wch (str) forms
    assert ps._tokenize("x") == ("char", "x")
    assert ps._tokenize("\n") == ("key", "enter")
    assert ps._tokenize("\x1b") == ("key", "esc")
    # getch (int) forms — the narrow-ncurses fallback path
    assert ps._tokenize(ord("a")) == ("char", "a")
    assert ps._tokenize(10) == ("key", "enter")
    assert ps._tokenize(27) == ("key", "esc")
    assert ps._tokenize(ps.curses.KEY_UP) == ("key", "up")
    assert ps._tokenize(ps.curses.KEY_BACKSPACE) == ("key", "backspace")
    assert ps._tokenize(3) == ("key", "interrupt")      # Ctrl-C as a byte
    assert ps._tokenize("\x03") == ("key", "interrupt")
    assert ps._tokenize(None) is None
