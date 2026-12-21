# Architecture

## The chain, end to end

```
[PhoneGUI app]                [Termux]                 [Lab machine: amd-halo]
 button tap ──▶ StartService(RUN_COMMAND intent) ──▶ bash -c "ssh -tt user@host '~/bin/lab-claude'"
                                                                      │ Tailscale (WireGuard, tailnet-only)
                                                                      ▼
                                                                 sshd ──▶ login shell -c
                                                                      │
                                                                      ▼
                                                         ~/bin/lab-claude ──▶ tmux new -As phonegui-claude
                                                                      │
                                                              ┌───────┴────────┐
                                                              ▼                ▼
                                                    pane: claude        pane: opencode -m ollama-local/…
                                                              │                │
                                                              ▼                ▼
                                                   Ollama (Anthropic-compatible  :11434/v1 (OpenAI-compatible)
                                                    /v1/messages)  ◀───────────┘
                                                              │
                                                              ▼
                                                    local models (qwen4:35b-a3b …)
```

1. **App tap → Termux.** The app fires the documented Termux `RunCommand` intent
   (action `com.termux.RUN_COMMAND`, component `com.termux/app.RunCommandService`,
   extras `com.termux.RUN_COMMAND_PATH` / `_ARGUMENTS` / `_BACKGROUND`). The
   permission `com.termux.permission.RUN_COMMAND` is `protectionLevel="dangerous"`,
   so the app requests it at runtime on first tap. Termux's default runner is
   `TERMINAL_SESSION`, which opens Termux's own terminal UI — a proven terminal for
   rich TUIs (alternate screen, true colour, mouse) that Claude Code and opencode need.
2. **Termux → lab machine.** Termux runs
   `ssh -tt -o StrictHostKeyChecking=accept-new user@host '~/bin/lab-<name>'`.
   The network path is the Tailscale tailnet only (MagicDNS name `amd-halo`, or the
   node's `100.x.y.z` IP). No ports are forwarded; nothing is exposed to the internet.
3. **ssh → tmux.** The remote command is executed by the login shell. The launcher
   (`~/bin/lab-claude`, `~/bin/lab-opencode`, `~/bin/lab-shell`) does one thing:
   `tmux new -As phonegui-<name> "<command>"` — create the session if absent, attach
   if present. Sessions outlive the phone connection.
4. **tmux pane → agent.** Each launcher's pane command sources
   `~/.config/phonegui/agent.env` and execs the agent (`claude`, or
   `opencode -m ollama-local/qwen4:35b-a3b`). Sourcing the env file inside the pane
   command makes model wiring deterministic regardless of how the tmux server was
   started or which shell rc files run over SSH.
5. **Agent → Ollama.** Two independent wirings, both verified on this machine:
   - **Claude Code:** Ollama (≥ 0.40) exposes a native Anthropic-compatible Messages
     API. `ANTHROPIC_BASE_URL=http://127.0.0.1:11434` +
     `ANTHROPIC_DEFAULT_{SONNET,OPUS,HAIKU}_MODEL=qwen4:35b-a3b` (see
     `server/env/agent.env`). Verified: `POST :11434/v1/messages` returns a real
     Anthropic-format response, and this repo's own build session ran on that wiring.
   - **opencode:** opencode's model registry (models.dev) has **no local `ollama`
     provider** — only `ollama-cloud` (hosted). So the setup registers a custom
     provider `ollama-local` (`npm: @ai-sdk/openai-compatible`,
     `baseURL: http://127.0.0.1:11434/v1`) in `~/.config/opencode/opencode.jsonc`.
     Verified: `opencode models` lists it and a live completion round-trips.

## Component inventory

| Piece | Where it lives | Owns |
|---|---|---|
| PhoneGUI app | `android/` | Buttons, settings (host/user), permission handling, firing the Termux intent |
| Termux | phone (installed once) | Terminal rendering, ssh client, key storage |
| `phone/setup-termux.sh` | phone | One-time: openssh, ed25519 key, ssh config, key push to lab |
| `server/setup.sh` | lab machine | Idempotent install of everything below |
| `~/bin/lab-*` | lab machine | tmux session create-or-attach; pane env sourcing |
| `~/.config/phonegui/agent.env` | lab machine | Claude Code → Ollama env (model aliases) |
| `~/.config/opencode/opencode.jsonc` | lab machine | `ollama-local` provider + models (merged, backup kept) |

## Failure domains

| Failure | Symptom on phone | Where to look |
|---|---|---|
| Tailscale app off / phone off tailnet | ssh can't resolve/connect | Troubleshooting §1 |
| Key not installed on lab | password prompt or auth failure | `phone/setup-termux.sh` step 4 |
| tmux missing on lab | launcher errors in Termux | `server/verify.sh` |
| opencode config not merged | `Model not found: ollama-local/…` | re-run `server/setup.sh` |
| Ollama down | agent hangs/errors | `server/verify.sh`, `ollama list` |
| Termux permission denied | nothing happens on tap | App → Settings → Permissions (or reinstall app) |

## Extension points

- **More lab machines:** run `server/setup.sh` on each; switch target in app Settings.
- **More models:** edit `agent.env` / `merge_opencode_config.py`, re-run setup.
- **New session types:** add a `server/bin/lab-<name>` launcher and a button in
  `MainActivity.java` (the button→intent→`~/bin/lab-<name>` mapping is the only coupling).