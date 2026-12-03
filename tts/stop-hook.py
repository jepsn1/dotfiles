#!/usr/bin/env python3
"""Claude Code Stop hook: save the final reply as speakable text; speak it if auto-read is on.

State in ~/.cache/claude-tts/:
  last.txt   cleaned text of the latest reply (any session)
  by-pid/<claude pid>.txt   same, per Claude session (claude-say reads the focused window's)
  auto       exists = auto-read on
  skip-next  exists = ignore this reply (set by /speak so its own reply isn't saved/spoken)

Jarvis session (env JARVIS=1, see dotfiles/jarvis): always spoken with priority. Reply = spoken
line(s), optionally `---` then detail. Appended to ~/.cache/jarvis/log.jsonl for the bar panel.
"""

import json
import os
import re
import sys
import time
import urllib.request

STATE = os.path.expanduser("~/.cache/claude-tts")
PORT = os.environ.get("CLAUDE_TTS_PORT", "7723")


def final_reply(transcript: str) -> str:
    """Text blocks of the last assistant message run, after the last tool call."""
    parts = []
    with open(transcript) as f:
        lines = f.readlines()
    for line in reversed(lines):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if e.get("type") not in ("assistant", "user"):
            continue
        content = e.get("message", {}).get("content")
        if e["type"] == "user" or not isinstance(content, list):
            break
        blocks = [b for b in content if isinstance(b, dict)]
        if any(b.get("type") == "tool_use" for b in blocks):
            break
        parts[:0] = [b["text"] for b in blocks if b.get("type") == "text"]
    return "\n".join(parts)


def clean(md: str) -> str:
    t = re.sub(r"```.*?```", " ", md, flags=re.S)  # code blocks
    t = "\n".join(l for l in t.splitlines() if not l.lstrip().startswith("|"))  # tables
    t = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", t)  # links -> label
    t = re.sub(r"https?://\S+", "a link", t)
    t = re.sub(r"`([^`]{1,40})`", r"\1", t)  # short inline code -> plain
    t = re.sub(r"`[^`]*`", " ", t)  # long inline code -> drop
    t = re.sub(r"[~\w.-]*/(?:[\w.-]+/)+([\w.-]+)", r"\1", t)  # paths (2+ slashes) -> basename
    t = re.sub(r"^\s*#+\s*", "", t, flags=re.M)  # headings
    t = re.sub(r"^\s*(?:[-*+]|\d+\.)\s+", "", t, flags=re.M)  # list markers
    t = re.sub(r"[*_~]{1,3}([^*_~\n]+)[*_~]{1,3}", r"\1", t)  # bold/italic
    t = t.replace("→", " to ").replace("&", " and ").replace("≈", "about ")
    t = re.sub(r"[^\w\s.,!?;:'\"()%$€£+=/-]", " ", t)  # emoji, box chars
    t = re.sub(r"[ \t]+", " ", t)
    return re.sub(r"\n\s*\n+", "\n", t).strip()


def claude_pid() -> int | None:
    """PID of the Claude Code process running this hook (nearest ancestor named claude)."""
    pid = os.getppid()
    for _ in range(6):
        try:
            with open(f"/proc/{pid}/comm") as f:
                if f.read().strip() == "claude":
                    return pid
            with open(f"/proc/{pid}/stat") as f:
                pid = int(f.read().rsplit(")", 1)[1].split()[1])
        except (OSError, ValueError, IndexError):
            return None
    return None


def save_session(text: str):
    """Per-session copy, so claude-say can read the focused window's latest reply."""
    pid = claude_pid()
    if not pid or not text:
        return
    d = os.path.join(STATE, "by-pid")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, f"{pid}.txt"), "w") as f:
        f.write(text)
    for n in os.listdir(d):  # drop files of sessions that have exited
        if n.endswith(".txt") and not os.path.exists(f"/proc/{n[:-4]}"):
            os.unlink(os.path.join(d, n))


def say(text: str, prio: bool = False):
    try:
        url = f"http://127.0.0.1:{PORT}/say" + ("?prio=1" if prio else "")
        urllib.request.urlopen(url, text.encode(), timeout=1)
    except OSError:
        pass


def jarvis(raw: str):
    parts = re.split(r"(?m)^\s*---\s*$", raw, maxsplit=1)
    summary = parts[0].strip()
    detail = parts[1].strip() if len(parts) > 1 else ""
    # The card/panel shows exactly what is spoken (cleaned text + the details hint), word for word.
    spoken = clean(summary)
    if spoken and detail:
        spoken += " Details are on screen."
    d = os.path.expanduser("~/.cache/jarvis")
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "log.jsonl"), "a") as f:
        f.write(json.dumps({"role": "jarvis", "text": spoken, "detail": detail, "ts": time.time()}) + "\n")
    with open(os.path.join(d, "state"), "w") as f:
        f.write("idle")
    try:
        os.unlink(os.path.join(d, "status.json"))  # the reply replaces the running status line
    except OSError:
        pass
    save_session(clean(summary))
    if spoken:
        say(spoken, prio=True)
    import subprocess  # wake the bar widget now instead of on its next poll
    subprocess.Popen(["omarchy-shell", "jepsn.jarvis", "live"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def is_jarvis() -> bool:
    """JARVIS=1, or (herdr restores sessions without env) this pane is the herdr agent named jarvis running in the jarvis project dir."""
    if os.environ.get("JARVIS") == "1":
        return True
    pane = os.environ.get("HERDR_PANE_ID")
    if not pane:
        return False
    import subprocess
    try:
        out = subprocess.run(["herdr", "agent", "get", "jarvis"], capture_output=True, text=True, timeout=3).stdout
        a = json.loads(out)["result"]["agent"]
        home = os.path.realpath(os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "jarvis"))
        # names aren't unique across machines/sessions: also require the Jarvis project dir
        return a["pane_id"] == pane and os.path.realpath(a.get("cwd", "")) == home
    except Exception:
        return False


def main():
    data = json.load(sys.stdin)
    os.makedirs(STATE, exist_ok=True)
    if is_jarvis():  # before skip-next: Jarvis replies are never skipped
        raw = data.get("last_assistant_message")
        raw = raw if isinstance(raw, str) else ""
        if not raw and data.get("transcript_path"):
            raw = final_reply(data["transcript_path"])
        return jarvis(raw)
    skip = os.path.join(STATE, "skip-next")
    if os.path.exists(skip):
        os.unlink(skip)
        return
    raw = data.get("last_assistant_message")
    raw = raw if isinstance(raw, str) else ""
    if not raw and data.get("transcript_path"):
        raw = final_reply(data["transcript_path"])
    text = clean(raw)
    if not text:
        return
    with open(os.path.join(STATE, "last.txt"), "w") as f:
        f.write(text)
    save_session(text)
    if os.path.exists(os.path.join(STATE, "auto")):
        say(text)


if __name__ == "__main__":
    try:
        main()
    except Exception as e:  # never break Claude over TTS
        print(f"claude-tts hook: {e}", file=sys.stderr)
