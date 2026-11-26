---
description: Install the session-continuity CLIs (claude-resume, paused-sessions) onto your PATH.
---

The `session-continuity` plugin bundles two shell command-line tools — `claude-resume`
and `paused-sessions` — that a plugin install does not place on your `PATH` by itself.
This command runs their installers, which symlink them into `~/.local/bin`.

Run both installers:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/cli/claude-resume/install.sh"
bash "${CLAUDE_PLUGIN_ROOT}/cli/paused-sessions/install.sh"
```

Then confirm both resolve:

```bash
which claude-resume paused-sessions
```

If `~/.local/bin` is not on the user's `$PATH`, tell them to add it to their shell
profile (`export PATH="$HOME/.local/bin:$PATH"`). The symlinks point back into the
installed plugin, so re-run this command after the plugin updates if a link breaks.
