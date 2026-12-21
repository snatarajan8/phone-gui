#!/usr/bin/env bash
# End-to-end check of the PhoneGUI server side. Run on the lab machine.
# Exits non-zero if any check fails.
set -uo pipefail

PASS=0; FAIL=0
ok()  { printf 'PASS  %s\n' "$*"; PASS=$((PASS+1)); }
bad() { printf 'FAIL  %s\n' "$*"; FAIL=$((FAIL+1)); }

# 1. tmux
if command -v tmux >/dev/null 2>&1; then ok "tmux installed ($(tmux -V 2>/dev/null))"; else bad "tmux missing"; fi

# 2. ollama serving
if curl -sf -m 5 http://127.0.0.1:11434/api/version >/dev/null 2>&1; then
  ok "ollama serving ($(curl -s -m 5 http://127.0.0.1:11434/api/version 2>/dev/null))"
else
  bad "ollama not responding on 127.0.0.1:11434"
fi

# 3. Anthropic-compatible endpoint answers with the configured model
ENV_FILE="$HOME/.config/phonegui/agent.env"
if [ -f "$ENV_FILE" ]; then
  # shellcheck disable=SC1090
  ( set -a; . "$ENV_FILE"; set +a
    base="${ANTHROPIC_BASE_URL:-http://127.0.0.1:11434}"
    model="${ANTHROPIC_DEFAULT_SONNET_MODEL:-}"
    tmp="$(mktemp)"
    code="$(curl -s -o "$tmp" -w '%{http_code}' -m 90 "$base/v1/messages" \
      -H 'content-type: application/json' \
      -d "{\"model\":\"$model\",\"max_tokens\":8,\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}" 2>/dev/null || echo 000)"
    if [ "$code" = "200" ] && grep -q '"role":"assistant"' "$tmp" 2>/dev/null; then
      ok "anthropic endpoint answers (model $model)"
    else
      bad "anthropic endpoint check failed (http $code) — see $tmp"
    fi
    rm -f "$tmp"
  )
else
  bad "$ENV_FILE missing — run server/setup.sh"
fi

# 4. opencode config has the ollama-local provider
if python3 - <<'PY' 2>/dev/null
import json, re, sys
from pathlib import Path
p = Path.home() / ".config/opencode/opencode.jsonc"
if not p.exists():
    sys.exit(1)
text = p.read_text()
try:
    cfg = json.loads(text)
except json.JSONDecodeError:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"(?m)//[^\n]*", "", text)
    cfg = json.loads(text)
prov = cfg.get("provider", {})
assert "ollama-local" in prov, "ollama-local provider missing"
assert prov["ollama-local"].get("options", {}).get("baseURL", "").startswith("http"), "bad baseURL"
sys.exit(0)
PY
then
  ok "opencode config has ollama-local provider"
else
  bad "opencode config missing ollama-local provider — run server/setup.sh"
fi

# 5. launchers installed and executable
for n in claude opencode shell; do
  if [ -x "$HOME/bin/lab-$n" ]; then ok "~/bin/lab-$n executable"; else bad "~/bin/lab-$n missing — run server/setup.sh"; fi
done

# 6. agents on PATH
command -v claude >/dev/null 2>&1 && ok "claude on PATH" || bad "claude not on PATH"
command -v opencode >/dev/null 2>&1 && ok "opencode on PATH" || bad "opencode not on PATH"

# 7. sshd reachable locally (the phone connects via tailscale to this sshd)
if systemctl is-active --quiet ssh 2>/dev/null || systemctl is-active --quiet sshd 2>/dev/null; then
  ok "sshd active"
else
  bad "sshd not active (systemctl is-active ssh|sshd)"
fi

# 8. tailscale online
if command -v tailscale >/dev/null 2>&1 && [ -n "$(tailscale ip -4 2>/dev/null)" ]; then
  ok "tailscale online ($(tailscale ip -4 2>/dev/null))"
else
  bad "tailscale not online / not installed"
fi

printf '\n%s pass, %s fail\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0