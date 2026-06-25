#!/usr/bin/env python3
"""
Vibe Notch statusLine hook.

Claude Code passes a JSON blob on stdin when rendering the status line. For
subscribers (after the first API response) that blob contains the OFFICIAL
usage figures:

    "rate_limits": {
      "five_hour": { "used_percentage": 0-100, "resets_at": <unix> },
      "seven_day": { "used_percentage": 0-100, "resets_at": <unix> }
    }

This script:
  1. Persists those figures to <claudeDir>/.vibe-notch-usage.json (atomic) so
     the Vibe Notch app can read exact Claude usage — no estimation.
  2. Prints one compact usage line for the Claude Code status bar.

It must never fail loudly: any error => empty status line, no crash.
"""

import json
import os
import sys
import tempfile
import time


def main():
    try:
        data = json.load(sys.stdin)
    except Exception:
        return

    rate_limits = data.get("rate_limits") or {}
    out = {"updated_at": int(time.time())}

    for key in ("five_hour", "seven_day"):
        window = rate_limits.get(key) or {}
        pct = window.get("used_percentage")
        if isinstance(pct, (int, float)):
            out[key] = {"used_percentage": pct, "resets_at": window.get("resets_at")}

    # Persist to <claudeDir>/.vibe-notch-usage.json. This script lives in
    # <claudeDir>/hooks/, so claudeDir is two levels up.
    try:
        hooks_dir = os.path.dirname(os.path.abspath(__file__))
        claude_dir = os.path.dirname(hooks_dir)
        target = os.path.join(claude_dir, ".vibe-notch-usage.json")
        fd, tmp = tempfile.mkstemp(dir=claude_dir, prefix=".vnu", suffix=".tmp")
        with os.fdopen(fd, "w") as f:
            json.dump(out, f)
        os.replace(tmp, target)
    except Exception:
        pass

    # Status-bar line (user opted to show usage in the Claude Code status bar).
    parts = []
    for key, label in (("five_hour", "5h"), ("seven_day", "7d")):
        if key in out:
            remaining = max(0, round(100 - out[key]["used_percentage"]))
            parts.append("%s %d%% left" % (label, remaining))

    if parts:
        sys.stdout.write("◔ " + " · ".join(parts))
    else:
        # No usage yet — fall back to the model name so the bar isn't blank.
        model = (data.get("model") or {}).get("display_name") or ""
        sys.stdout.write(model)


if __name__ == "__main__":
    main()
