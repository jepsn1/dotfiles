#!/usr/bin/env bash
# Claude TTS: Kokoro voice server, Stop hook, claude-say/claude-hush, Hyprland keys.
# Idempotent. Run standalone: bash ~/dotfiles/tts/install.sh
set -euo pipefail
TTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA="$HOME/.local/share/claude-tts"
REL="https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0"

# desktop only: skip on headless/server boxes (no Hyprland or no PipeWire)
if ! command -v hyprctl >/dev/null || ! command -v pw-play >/dev/null; then
  echo "claude-tts: no Hyprland/PipeWire, skipping"; exit 0
fi
command -v uv >/dev/null || { echo "claude-tts: needs uv, skipping" >&2; exit 0; }
mkdir -p "$DATA" "$HOME/.cache/claude-tts" "$HOME/.local/bin" "$HOME/.config/systemd/user"

# python env + model (model ~350MB, downloaded not committed)
[ -x "$DATA/venv/bin/python" ] || uv venv -q -p 3.12 "$DATA/venv"
VIRTUAL_ENV="$DATA/venv" uv pip install -q kokoro-onnx soundfile
# NVIDIA GPU: swap in the CUDA build (~2GB incl. CUDA/cuDNN libs; ~0.2s to first audio vs ~0.6s CPU).
# Both packages provide the `onnxruntime` module, so only one may be installed.
if command -v nvidia-smi >/dev/null && nvidia-smi -L >/dev/null 2>&1; then
  VIRTUAL_ENV="$DATA/venv" uv pip uninstall -q onnxruntime 2>/dev/null || true
  VIRTUAL_ENV="$DATA/venv" uv pip install -q "onnxruntime-gpu[cuda,cudnn]"
fi
for f in kokoro-v1.0.onnx voices-v1.0.bin; do
  [ -s "$DATA/$f" ] || curl -fSL# -o "$DATA/$f" "$REL/$f"
done

# commands
for c in claude-say claude-hush; do ln -sfn "$TTS/$c" "$HOME/.local/bin/$c"; done

# background server
ln -sfn "$TTS/claude-tts.service" "$HOME/.config/systemd/user/claude-tts.service"
systemctl --user daemon-reload
systemctl --user enable --now claude-tts.service
systemctl --user restart claude-tts.service

# reverse tunnel so server Claude sessions can speak here (needs the herdr-marcus alias, see ssh/)
ln -sfn "$TTS/claude-tts-tunnel.service" "$HOME/.config/systemd/user/claude-tts-tunnel.service"
systemctl --user daemon-reload
if ssh -G herdr-marcus 2>/dev/null | grep -qx 'hostname metal.jepsn.com'; then
  systemctl --user enable --now claude-tts-tunnel.service
fi

# Claude Code Stop hook (added once to ~/.claude/settings.json)
S="$HOME/.claude/settings.json"; HOOK="$TTS/stop-hook.py"
[ -f "$S" ] || echo '{}' >"$S"
if ! grep -qF "$HOOK" "$S"; then
  tmp="$(mktemp)"
  jq --arg c "$HOOK" '.hooks.Stop += [{"hooks":[{"type":"command","command":$c,"timeout":10}]}]' "$S" >"$tmp" && mv "$tmp" "$S"
fi

# Jarvis status lines: PreToolUse hook speaks what Jarvis is about to do (Jarvis session only)
SH="$TTS/status-hook.py"
if ! grep -qF "$SH" "$S"; then
  tmp="$(mktemp)"
  jq --arg c "$SH" '.hooks.PreToolUse += [{"hooks":[{"type":"command","command":$c,"timeout":5}]}]' "$S" >"$tmp" && mv "$tmp" "$S"
fi

# Hyprland keys (SUPER+ALT+R read, SUPER+ALT+X stop)
B="$HOME/.config/hypr/bindings.lua"
if [ -f "$B" ] && ! grep -qF "$TTS/hypr.lua" "$B"; then
  printf '\n-- Claude TTS keys (dotfiles/tts)\ndofile("%s")\n' "$TTS/hypr.lua" >>"$B"
fi

echo "claude-tts installed. /speak on|off, SUPER+ALT+R read latest, SUPER+ALT+X stop."
