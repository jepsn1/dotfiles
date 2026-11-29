-- Jarvis: talk key + start at login. Loaded from ~/.config/hypr/bindings.lua (dotfiles/jarvis/install.sh).
local bin = os.getenv("HOME") .. "/.local/bin/"
o.bind("SUPER + ALT + J", "Talk to Jarvis", bin .. "jarvis-talk")
o.launch_on_start(bin .. "jarvis-up")
-- herdr in its own terminal window; focuses it if already open
o.bind("SUPER + ALT + H", "Herdr", "omarchy-launch-or-focus-tui herdr")
