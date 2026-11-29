-- Jarvis: talk key + start at login. Loaded from ~/.config/hypr/bindings.lua (dotfiles/jarvis/install.sh).
local bin = os.getenv("HOME") .. "/.local/bin/"
o.bind("SUPER + ALT + J", "Talk to Jarvis", bin .. "jarvis-talk")
o.launch_on_start(bin .. "jarvis-up")

-- Alt+Space = Jarvis (was Omarchy's dictation toggle); Superwhisper dictation moves to Alt+Shift+Space.
o.rebind("ALT + SPACE", "Talk to Jarvis", bin .. "jarvis-talk")
o.bind("ALT + SHIFT + SPACE", "Toggle dictation", "omarchy-dictation toggle")
