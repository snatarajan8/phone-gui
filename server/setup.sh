#!/usr/bin/env bash
# Idempotent lab-side setup for PhoneGUI. Run on the machine that hosts the agent
# sessions (e.g. amd-halo). Safe to re-run after edits to env/ or merge script.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }

# 1. tmux (required by the launchers)
if command -v tmux >/dev/null 2>&1; then
  log "tmux present ($(tmux -V))"
else
  warn "tmux not found — install it (e.g. sudo apt install tmux). Launchers need it."
fi

# 2. session launchers → ~/bin
log "installing ~/bin/lab-* launchers"
mkdir -p "$HOME/bin"
install -m 755 "$HERE"/bin/lab-* "$HOME/bin/"

# 3. ~/bin on PATH for interactive shells (append once; the app itself uses ~ paths)
if [ -f "$HOME/.profile" ] && ! grep -qs 'HOME/bin' "$HOME/.profile"; then
  printf '\n# PhoneGUI session launchers\nexport PATH="$HOME/bin:$PATH"\n' >> "$HOME/.profile"
  log "added ~/bin to PATH in ~/.profile"
fi

# 4. agent env (Claude Code → Ollama wiring)
ENV_DIR="$HOME/.config/phonegui"
mkdir -p "$ENV_DIR"
if [ -f "$ENV_DIR/agent.env" ] && ! cmp -s "$HERE/env/agent.env" "$ENV_DIR/agent.env"; then
  cp "$ENV_DIR/agent.env" "$ENV_DIR/agent.env.bak-$(date +%Y%m%d-%H%M%S)"
  log "backed up existing agent.env"
fi
install -m 600 "$HERE/env/agent.env" "$ENV_DIR/agent.env"
log "wrote $ENV_DIR/agent.env (mode 600)"

# 5. opencode ollama-local provider (merge, backup kept by the python script)
if [ -f "$HOME/.config/opencode/opencode.jsonc" ] || command -v opencode >/dev/null 2>&1; then
  log "merging ollama-local provider into opencode config"
  python3 "$HERE/merge_opencode_config.py"
else
  warn "no opencode config found — skipped provider merge (re-run setup.sh after installing opencode)"
fi

# 6. report
log "server-side setup complete."
if command -v tailscale >/dev/null 2>&1; then
  printf '    tailscale ipv4: %s\n    hostname:         %s\n' \
    "$(tailscale ip -4 2>/dev/null || echo '?')" "$(hostname 2>/dev/null || echo '?')"
fi
cat <<'EOF'

Next steps:
  - phone:  run phone/setup-termux.sh inside Termux (ssh key + config)
  - build:  android/build.sh → android/build/PhoneGUI.apk, transfer, install
  - check:  server/verify.sh
EOF