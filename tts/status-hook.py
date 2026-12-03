#!/usr/bin/env python3
"""Claude Code PreToolUse hook: Jarvis session only. Speaks a short status line before it
works ("Looking at the herdr agents"), so you hear what is going on during a long turn.
Uses the Bash tool's own plain-language description, or a fixed phrase per tool.
Rate-limited so a burst of tool calls doesn't chatter; never blocks the tool call.
"""

import importlib.util
import json
import os
import re
import sys
import time
import urllib.request

STATE = os.path.expanduser("~/.cache/claude-tts")
MIN_GAP = float(os.environ.get("JARVIS_STATUS_GAP", "4"))  # seconds between status lines

_spec = importlib.util.spec_from_file_location("stop_hook", os.path.join(os.path.dirname(os.path.realpath(__file__)), "stop-hook.py"))
sh = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(sh)


def phrase(tool: str, inp: dict) -> str:
    base = lambda p: os.path.basename(str(p or "").rstrip("/")) or "a file"
    if tool == "Bash":
        d = str(inp.get("description") or "").strip()
        cmd = str(inp.get("command") or "")
        # silent: no description (never say "running a command"), or routine background polling
        if not d or inp.get("run_in_background") or re.search(r"watch-worker|herdr\b.*\b(agent (get|list|read)|workspace list|tab list)|pgrep|\bsleep\b", cmd):
            return ""
        return d
    return {
        "Read": lambda: f"Reading {base(inp.get('file_path'))}",
        "Edit": lambda: f"Editing {base(inp.get('file_path'))}",
        "Write": lambda: f"Writing {base(inp.get('file_path'))}",
        "NotebookEdit": lambda: f"Editing {base(inp.get('notebook_path'))}",
        "Grep": lambda: "Searching the code",
        "Glob": lambda: "Looking for files",
        "Agent": lambda: "Handing that to an agent",
        "WebSearch": lambda: "Searching the web",
        "WebFetch": lambda: "Reading a web page",
        "Skill": lambda: "Loading a skill",
    }.get(tool, lambda: "")()


def main():
    try:
        data = json.load(sys.stdin)
        if not sh.is_jarvis():
            return
        text = phrase(data.get("tool_name", ""), data.get("tool_input") or {})
        text = re.sub(r"[`*_#/\\|<>]", " ", text)
        text = re.sub(r"\s+", " ", text).strip()[:90]
        if not text:
            return
        os.makedirs(STATE, exist_ok=True)
        stamp = os.path.join(STATE, "status-last")
        try:
            if time.time() - os.path.getmtime(stamp) < MIN_GAP:
                return
        except OSError:
            pass
        open(stamp, "w").close()
        try:  # status=1: the server plays it to the end and never cuts a reply short
            r = urllib.request.urlopen(f"http://127.0.0.1:{sh.PORT}/say?status=1", text.encode(), timeout=1).read()
        except OSError:
            return
        if r != b"ok":  # busy: not spoken, so not shown either
            return
        d = os.path.expanduser("~/.cache/jarvis")  # the corner card shows what is being said, live
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "status.json.tmp"), "w") as f:
            json.dump({"text": text, "ts": time.time()}, f)
        os.replace(os.path.join(d, "status.json.tmp"), os.path.join(d, "status.json"))
        import subprocess
        subprocess.Popen(["omarchy-shell", "jepsn.jarvis", "refresh"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception:
        pass  # a status line must never break a tool call


if __name__ == "__main__":
    main()
