# Troubleshooting

Run `server/verify.sh` on the lab machine first — it checks every server-side link in
the chain and tells you which one is broken.

## 1. Button tap does nothing / "Termux not installed" dialog

- **Termux missing or wrong build:** the app looks for package `com.termux`. The
  F-Droid build uses that id; some GitHub *debug* builds use `com.termux.debug` or a
  suffixed id. Install the F-Droid build (or a GitHub release APK whose package id is
  `com.termux`).
- **Permission denied:** the app needs `com.termux.permission.RUN_COMMAND` (a
  dangerous permission → runtime prompt). If you denied it once, Android won't ask
  again: Settings → Apps → PhoneGUI → Permissions, or reinstall the app.
- **Check manually:** in Termux run
  `am start-service -a com.termux.RUN_COMMAND --es com.termux.RUN_COMMAND_PATH /data/data/com.termux/files/usr/bin/bash --esa com.termux.RUN_COMMAND_ARGUMENTS '-c','echo hello'`
  — if that works, Termux's side is fine and the issue is in the app.

## 2. ssh errors in Termux (resolution / connection)

- `Could not resolve hostname amd-halo` → MagicDNS not reaching the phone. In the app
  Settings, set host to the lab's Tailscale IPv4 (e.g. `100.100.11.56`; find it with
  `tailscale ip -4` on the lab). Also check the Tailscale app is connected on the phone.
- Connection timed out → Tailscale app off on phone or lab, or the two devices aren't
  on the same tailnet. `tailscale status` on both.
- `REMOTE HOST IDENTIFICATION HAS CHANGED` → the lab node was rebuilt/rekeyed. On the
  phone: `ssh-keygen -R "[amd-halo]:22"` (and similarly for the IP).

## 3. ssh asks for a password every time

The phone key isn't in the lab's `authorized_keys`. Re-run `phone/setup-termux.sh`
(it pushes the key), or manually append
`~/.ssh/id_ed25519_phonegui.pub` to `~/.ssh/authorized_keys` on the lab.

## 4. Claude session errors with auth / model

- The pane must source `~/.config/phonegui/agent.env` — the launchers do this. If you
  ran `claude` manually outside a launcher, the env isn't set and Claude Code will try
  to talk to Anthropic's real API. Use `~/bin/lab-claude`.
- `model not found` from Ollama → the model in `agent.env` isn't pulled: `ollama list`
  and compare; edit `server/env/agent.env` + re-run `server/setup.sh`.
- `[claude-code:unrecognized_model]` warning line → expected and harmless: `qwen4:*`
  isn't in Claude Code's built-in registry, but it still serves requests through
  `ANTHROPIC_BASE_URL`. Note headless `claude -p` mode additionally requires a
  non-empty `ANTHROPIC_API_KEY` (the dummy `ollama` value in `agent.env` covers it).

## 5. opencode: `Model not found: ollama-local/…` or provider missing

The merge didn't run or the config was overwritten. Re-run `server/setup.sh`, then
confirm: `python3 -c "import json,os;print('ollama-local' in json.load(open(os.path.expanduser('~/.config/opencode/opencode.jsonc'))).get('provider',{}))"` → `True`.
Your pre-merge config is kept at `~/.config/opencode/opencode.jsonc.bak-pre-phonegui`.

## 6. opencode tool-calling feels weak with a local model

Agent quality depends on the model's tool-calling. `qwen4:35b-a3b` and the qwen3.6
family handle it; small models (`mistral-5-nano`) may fumble tools. Switch models per
session with `/models` in the TUI, or change the pinned default in `~/bin/lab-opencode`
(`PHONEGUI_OPENCODE_MODEL`).

## 7. APK won't install / "app not trusted"

Android blocks unknown-source installs by default: allow the install source (browser /
Files) when prompted. If an update fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`,
the installed APK was signed with a different key (e.g. rebuilt after losing
`android/keystore/`) — uninstall the old app first, or restore the backed-up keystore.

## 8. Session feels slow / model streams badly

- Ollama loading a big model cold: first token latency is model-load time. Keep a
  session warm (tmux keeps it alive) or use a smaller model.
- Check `ollama ps` while the session runs to see what's resident.

## 9. Everything worked yesterday

- Tailscale expired/rekeyed? `tailscale status` on both ends; re-login on the phone.
- Did something rewrite `~/.config/opencode/opencode.jsonc`? Re-run `server/setup.sh`.
- `server/verify.sh` localises most of this.