# PhoneGUI

One-tap **Claude Code** and **opencode** sessions from an Android phone, running
on a home-lab machine and backed by local [Ollama](https://ollama.com) models.

Tap a button in the app → the phone SSHes over Tailscale into the lab machine →
a tmux session runs `claude` or `opencode` against Ollama models on that machine.
The session lives on the lab machine, so it survives the phone locking, losing
signal, or being closed — tap the button again and you're back in the same session.

```
Phone (PhoneGUI app)                     Lab machine (e.g. amd-halo)
┌──────────────────────┐                  ┌─────────────────────────────────┐
│  [Claude] [opencode] │── Tailscale ───▶│ sshd                          │
│  [Shell]  [Settings] │   (WireGuard)   │  └─ tmux session (phonegui-*)   │
└──────────────────────┘                  │      ├─ claude ──▶ Ollama      │
        ▲                                 │      └─ opencode ─▶ Ollama   │
        └── Termux runs the ssh command     │            (qwen4:35b-a3b)    │
            (Termux renders the terminal)    └─────────────────────────────────┘
```

## Why this shape

The app is a small launcher, not a terminal emulator: it hands the actual SSH
command to [Termux](https://termux.com), which provides a battle-tested terminal
for rich TUIs like Claude Code and opencode. Design decisions and rejected
alternatives are recorded as ADRs in [`docs/adr/`](docs/adr/).

## Quick start

Full instructions: [docs/INSTALL.md](docs/INSTALL.md). Summary:

1. **Build the APK** (on the lab machine): `android/build.sh` → `android/build/PhoneGUI.apk`
2. **Phone prerequisites**: Tailscale app (logged into your tailnet) + Termux (F-Droid build)
3. **One-time phone setup**: run `phone/setup-termux.sh` inside Termux (installs openssh,
   generates a key, pushes it to the lab machine)
4. **Transfer + install the APK** on the phone (see INSTALL.md for options)
5. **Tap a button.** First tap asks for the Termux run-command permission; after that it's one tap.

## Repo layout

```
android/          The APK project (Java, zero external dependencies) + build.sh
server/           Lab-side pieces: tmux session launchers, agent env, opencode config merge
phone/            One-time Termux setup script (run on the phone)
docs/             INSTALL, ARCHITECTURE, TROUBLESHOOTING + ADRs
```

| Path | Purpose |
|---|---|
| `android/build.sh` | Bootstraps a JDK 17 + Android SDK toolchain (gitignored) and builds a signed `PhoneGUI.apk` without Gradle |
| `android/app/src/main/` | App source: single activity, three session buttons + settings |
| `server/setup.sh` | Idempotent installer: puts `lab-*` launchers in `~/bin`, writes `~/.config/phonegui/agent.env`, merges the Ollama provider into opencode's config |
| `server/verify.sh` | Checks the whole server-side chain end to end |
| `server/bin/lab-{claude,opencode,shell}` | tmux session launchers (create-or-attach) |
| `server/env/agent.env` | `ANTHROPIC_*` env pointing Claude Code at Ollama's Anthropic-compatible endpoint |
| `server/merge_opencode_config.py` | Adds the `ollama-local` provider to `~/.config/opencode/opencode.jsonc` (backs it up first) |
| `phone/setup-termux.sh` | Run inside Termux on the phone: openssh, ed25519 key, ssh config, key push |

## Customising

- **Different models** — edit `server/env/agent.env` (Claude) and the `models` map in
  `server/merge_opencode_config.py` (opencode), then re-run `server/setup.sh`.
- **Different lab machine / user** — the app's Settings button (stored on the phone);
  server-side launchers are per-machine via `server/setup.sh`.
- **More machines** — run `server/setup.sh` on each; point the app at each via Settings.

## Security notes

- Everything stays inside your Tailscale tailnet; no ports are forwarded and the app
  needs no internet permission.
- SSH uses a dedicated ed25519 key (`~/.ssh/id_ed25519_phonegui` on the phone).
- The signing keystore (`android/keystore/`) is gitignored — **back it up** if you
  rebuild on another machine, or APK updates will require an uninstall (see
  [ADR-0004](docs/adr/0004-build-toolchain.md)).

## Documentation

- [docs/INSTALL.md](docs/INSTALL.md) — step-by-step install (phone + lab)
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — how a button tap becomes a model response
- [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) — symptoms → causes → fixes
- [docs/SECURITY.md](docs/SECURITY.md) — security review: findings, fixes, remaining gaps
- [docs/adr/](docs/adr/) — six ADRs recording every design decision