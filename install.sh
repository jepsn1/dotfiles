#!/usr/bin/env bash
# Personal setup. No sudo needed except the optional keyd step, so it also
# runs as a worker user (see worker/new-worker.sh).

DOTFILES="$HOME/dotfiles"

if command -v i3 >/dev/null 2>&1; then
  mkdir -p "$HOME/.config/i3"
  rm -f "$HOME/.config/i3/config"
  ln -s "$DOTFILES/i3/config" "$HOME/.config/i3/config"
fi

ln -sfn "$DOTFILES/.tmux.conf" "$HOME/.tmux.conf"

# ghostty terminfo, so tmux works over ssh from ghostty (installs to ~/.terminfo)
infocmp -x xterm-ghostty >/dev/null 2>&1 || tic -x "$DOTFILES/terminfo/ghostty.terminfo"

mkdir -p "$HOME/.local/bin"
# ~/.local/bin on PATH for non-login shells too (herdr panes run bash without ~/.profile)
grep -qF '$HOME/.local/bin' "$HOME/.bashrc" 2>/dev/null \
  || printf '\n# user bin (claude, herdr) also for non-login shells, e.g. herdr panes\nexport PATH="$HOME/.local/bin:$PATH"\n' >>"$HOME/.bashrc"
rm -f "$HOME/.local/bin/dev-tmux"
ln -s "$DOTFILES/dev-tmux" "$HOME/.local/bin/dev-tmux"

# jira helper (curl wrapper). Needs ~/.config/jira/env with JIRA_EMAIL, JIRA_TOKEN, JIRA_SITE (secret, not in this repo).
ln -sfn "$DOTFILES/jira" "$HOME/.local/bin/jira"
[ -f "$HOME/.config/jira/env" ] || echo "jira: create ~/.config/jira/env (chmod 600) with JIRA_EMAIL, JIRA_TOKEN, JIRA_SITE" >&2

# personal Hyprland overrides, loaded from the Omarchy bindings.lua
B="$HOME/.config/hypr/bindings.lua"
if [ -f "$B" ] && ! grep -qF "$DOTFILES/hypr/personal.lua" "$B"; then
  printf '\n-- Personal overrides (dotfiles/hypr)\ndofile("%s")\n' "$DOTFILES/hypr/personal.lua" >>"$B"
fi

# neovim config (public fork of kickstart.nvim)
if command -v nvim >/dev/null 2>&1 && [ ! -e "$HOME/.config/nvim" ]; then
  git clone -q https://github.com/jepsn1/kickstart.nvim "$HOME/.config/nvim"
fi

# claude: AGENTS.md, skills, statusline
bash "$DOTFILES/.agents/install.sh"

# ssh aliases for herdr server machines (laptop only: the server has no need for them)
if command -v hyprctl >/dev/null 2>&1; then
  mkdir -p "$HOME/.ssh" && touch "$HOME/.ssh/config"
  grep -qF "Include $DOTFILES/ssh/herdr.conf" "$HOME/.ssh/config" || grep -qF 'Include ~/dotfiles/ssh/herdr.conf' "$HOME/.ssh/config" \
    || { printf 'Include ~/dotfiles/ssh/herdr.conf\n\n' | cat - "$HOME/.ssh/config" >"$HOME/.ssh/config.new" && mv "$HOME/.ssh/config.new" "$HOME/.ssh/config"; }
  chmod 600 "$HOME/.ssh/config"
  # always-on dev-server tunnels (localhost:3000 etc. -> server), see ssh/herdr.conf
  mkdir -p "$HOME/.config/systemd/user"
  ln -sfn "$DOTFILES/ssh/dev-tunnel@.service" "$HOME/.config/systemd/user/dev-tunnel@.service"
  systemctl --user daemon-reload
  for u in marcus work1 work2; do systemctl --user enable --now "dev-tunnel@$u" 2>/dev/null || true; done
fi

# herdr sidebar shade follows the Omarchy theme (theme-set hook)
if [ -d "$HOME/.config/omarchy/hooks" ]; then
  mkdir -p "$HOME/.config/omarchy/hooks/theme-set.d"
  ln -sfn "$DOTFILES/herdr/theme-sync" "$HOME/.config/omarchy/hooks/theme-set.d/20-herdr-sidebar"
  grep -q '^sidebar_bg' "$HOME/.config/herdr/config.toml" 2>/dev/null \
    || echo "herdr: add 'sidebar_bg = \"\"' under [theme.custom] in ~/.config/herdr/config.toml for theme-sync" >&2
fi

# claude text-to-speech (Kokoro voice, /speak, SUPER+ALT+R/X)
bash "$DOTFILES/tts/install.sh"

# jarvis voice orchestrator (needs tts)
bash "$DOTFILES/jarvis/install.sh"

# keyd (optional): only offer if installed and interactive; binary may not be on PATH, so also check the unit
if command -v keyd >/dev/null 2>&1 || systemctl cat keyd.service >/dev/null 2>&1; then
  if [ -t 0 ]; then
    read -rp "keyd found. Link keyd config + restart keyd? [y/N] " ans
  fi
  if [[ ${ans:-} =~ ^[Yy]$ ]]; then
    sudo mkdir -p /etc/keyd
    sudo rm -f /etc/keyd/default.conf
    sudo ln -s "$DOTFILES/keyd/default.conf" /etc/keyd/default.conf
    sudo systemctl restart keyd || echo "warn: keyd restart failed; check 'systemctl status keyd'" >&2
  else
    echo "skipping keyd"
  fi
else
  echo "keyd not installed, skipping (https://github.com/rvaiya/keyd)"
fi
