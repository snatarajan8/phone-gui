#!/usr/bin/env bash
# One-time PhoneGUI setup — run inside Termux on the Android phone:
#
#   bash setup-termux.sh
#
# Override the defaults (Tailscale MagicDNS name + lab username) with:
#   PHONEGUI_HOST=100.100.11.56 PHONEGUI_USER=someuser bash setup-termux.sh
#
# Does: installs openssh, generates a dedicated ed25519 key, writes an ssh config
# alias `phonegui-lab`, pushes the public key to the lab machine, verifies.
set -euo pipefail

HOST="${PHONEGUI_HOST:-amd-halo}"
USER="${PHONEGUI_USER:-manicmessiah}"
KEY="$HOME/.ssh/id_ed25519_phonegui"
ALIAS="phonegui-lab"

log() { printf '==> %s\n' "$*"; }

# 1. openssh (provides ssh, ssh-keygen)
if ! command -v ssh >/dev/null 2>&1; then
  log "installing openssh (pkg)"
  pkg install -y openssh
fi

# 2. dedicated key
mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"
if [ ! -f "$KEY" ]; then
  log "generating ed25519 key $KEY"
  ssh-keygen -t ed25519 -N "" -C "phonegui@android" -f "$KEY"
fi

# 3. ssh config alias (append once)
CFG="$HOME/.ssh/config"
touch "$CFG"
chmod 600 "$CFG"
if ! grep -qs "^Host $ALIAS" "$CFG"; then
  log "adding '$ALIAS' to $CFG"
  [ -s "$CFG" ] && cp "$CFG" "$CFG.bak-phonegui"
  cat >> "$CFG" <<EOF

# PhoneGUI lab session
Host $ALIAS
  HostName $HOST
  User $USER
  IdentityFile $KEY
  StrictHostKeyChecking accept-new
EOF
else
  log "'$ALIAS' already in ssh config"
fi

# 4. push the public key to the lab machine
log "testing key auth to $ALIAS…"
if ssh -o BatchMode=yes -o ConnectTimeout=10 "$ALIAS" true 2>/dev/null; then
  log "key auth already works"
else
  log "installing public key on $USER@$HOST (password prompt may appear once)"
  if ! cat "$KEY.pub" | ssh -o StrictHostKeyChecking=accept-new "$USER@$HOST" \
      'umask 077; mkdir -p ~/.ssh; cat >> ~/.ssh/authorized_keys'; then
    cat >&2 <<EOF

Could not push the key automatically (password auth disabled? host unreachable?).
If the lab machine is unreachable, check the Tailscale app is connected on the
phone; otherwise append this public key to ~/.ssh/authorized_keys on the lab
machine by any means you have:

$(cat "$KEY.pub")
EOF
    exit 1
  fi
fi

# 5. verify end to end
log "verifying…"
ssh "$ALIAS" 'echo "connected: $(hostname) — tmux: $(tmux -V 2>/dev/null || echo MISSING)"'

cat <<'EOF'

Phone side is ready. Next (docs/INSTALL.md):
  1. Get PhoneGUI.apk onto the phone (scp via the alias, browser download over
     the tailnet, or adb — see INSTALL.md §2.4) and install it.
  2. Tap a button in the app; the first tap grants the Termux permission.
EOF