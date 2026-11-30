#!/usr/bin/env bash
# Jarvis: voice orchestrator (Claude in herdr) + bar widget + ALT+SPACE (and SUPER+ALT+J). Needs tts/ installed first.
# Idempotent. Run standalone: bash ~/dotfiles/jarvis/install.sh
set -euo pipefail
J="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v hyprctl >/dev/null || ! command -v herdr >/dev/null; then
  echo "jarvis: needs Hyprland + herdr, skipping"; exit 0
fi
command -v superwhisper >/dev/null || echo "jarvis: warning, superwhisper missing (voice input won't work; typed 'jarvis-talk \"...\"' still does)" >&2

mkdir -p "$HOME/.local/bin" "$HOME/.cache/jarvis" "$HOME/.config/omarchy/plugins"
for c in jarvis-up jarvis-talk; do ln -sfn "$J/$c" "$HOME/.local/bin/$c"; done

# bar widget
ln -sfn "$J/plugin" "$HOME/.config/omarchy/plugins/jepsn.jarvis"
if command -v omarchy >/dev/null; then
  omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
  jq -e '[.bar.layout[]?[]?.id] | index("jepsn.jarvis")' "$HOME/.config/omarchy/shell.json" >/dev/null 2>&1 \
    || omarchy bar put jepsn.jarvis >/dev/null 2>&1 || echo "jarvis: add the widget with: omarchy bar put jepsn.jarvis" >&2
fi

# talk key + start at login
B="$HOME/.config/hypr/bindings.lua"
if [ -f "$B" ] && ! grep -qF "$J/hypr.lua" "$B"; then
  printf '\n-- Jarvis (dotfiles/jarvis)\ndofile("%s")\n' "$J/hypr.lua" >>"$B"
fi

echo "jarvis installed. ALT+SPACE (or SUPER+ALT+J) talk, bar icon for the panel. Starts at login (or run: jarvis-up)."
echo "first run: Claude asks to trust ~/dotfiles/jarvis once; answer it in the jarvis herdr pane."
