---
name: speak
description: Text-to-speech for Claude replies. `/speak on` turns auto-read on, `/speak off` turns it off, `/speak` alone reads the latest reply aloud now. Use only when the user invokes /speak or asks to turn reply read-aloud on/off.
argument-hint: "[on|off]"
disable-model-invocation: true
allowed-tools: Bash(touch ~/.cache/claude-tts/*), Bash(rm -f ~/.cache/claude-tts/*), Bash(claude-say*)
---

Run exactly ONE Bash command based on the argument `$ARGUMENTS`, then reply with one short line (e.g. "Auto-read on."). Do nothing else.

- `on`  → `touch ~/.cache/claude-tts/skip-next ~/.cache/claude-tts/auto`
- `off` → `rm -f ~/.cache/claude-tts/auto && touch ~/.cache/claude-tts/skip-next`
- empty → `touch ~/.cache/claude-tts/skip-next && claude-say`

(`skip-next` stops this skill's own short reply from replacing the saved "latest reply". Keys: SUPER+ALT+R read latest, SUPER+ALT+X stop. Setup lives in ~/dotfiles/tts.)
