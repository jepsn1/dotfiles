-- Claude TTS keys. Loaded from ~/.config/hypr/bindings.lua (added by dotfiles/tts/install.sh).
local bin = os.getenv("HOME") .. "/.local/bin/"
o.bind("SUPER + ALT + R", "Read last Claude reply", bin .. "claude-say")
o.bind("SUPER + ALT + X", "Stop Claude speaking", bin .. "claude-hush")
