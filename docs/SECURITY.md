# Security review — PhoneGUI

**Date:** 2026-12-20 · **Scope:** the entire repo (all committed files) plus the
machine-level state the setup scripts create on the lab machine.
**Method:** full file-by-file manual review (the diff-based `security-review` skill
couldn't run — no remote base existed yet at review time), plus live machine checks:
sshd config, Ollama socket binding, tailscale state, GitHub auth.

## Threat model

The design keeps everything inside the Tailscale tailnet: no public listeners, no API
keys, no cloud dependencies. The trust boundaries are:

1. **Phone** — Termux (holds the SSH private key, renders the terminal), Tailscale app.
2. **Tailnet** — WireGuard mesh + Tailscale coordination; this is the real perimeter.
3. **Lab machine** — sshd, tmux sessions, Ollama (loopback-only, verified).
4. **GitHub repo** — code and docs only; contains no secrets by design.

Highest-value secrets: the phone's SSH private key, the Tailscale identity, and the
signing keystore on the lab machine. Everything below is graded against those three.

## Findings

| ID | Finding | Severity | Status |
|----|---------|----------|--------|
| F1 | App settings (host/user) were embedded unvalidated into the `bash -c` string Termux executes — shell-metacharacter injection. Self-inflicted only (the user types their own settings), but a typo'd or coerced value could execute arbitrary commands on the phone | Low | **Fixed** — regex validation (`SAFE_HOST`/`SAFE_USER`) in `MainActivity`; invalid input is rejected with a toast and never persisted |
| F2 | `agent.env` installed world-readable (644). Currently holds only a dummy key, but the pattern would carry real secrets if the wiring ever changes | Low | **Fixed** — `install -m 600` in `server/setup.sh` |
| F3 | Signing keystore password hardcoded in `build.sh`; keystore file could be world-readable | Low | **Fixed** — `PHONEGUI_KEYSTORE_PASS` env override (default unchanged so builds stay one-command); `chmod 600` on keystore creation |
| F4 | No checksum pinning for the bootstrapped toolchain downloads (Temurin JDK 17, Android cmdline-tools) | Low | **Accepted** — fetched over HTTPS from vendor-controlled domains (`api.adoptium.net` → GitHub releases, `dl.google.com`). The Temurin "latest 17 ga" URL intentionally moves, so pinning a hash would break on every JDK update. Revisit if builds ever run on untrusted hosts or reproducibility is required |
| F5 | Pushing to GitHub exposes homelab details (GitHub username, hostname `amd-halo`, tailnet IP `100.100.11.56`) | Medium | **Owner decision (2026-12-21): repo made public, as-is.** Exposure accepted: the tailnet IP is CGNAT-space (100.64.0.0/10), unroutable outside the owner's tailnet; hostname/username are low-sensitivity. No secrets are in the repo (gap #5 rule holds) |
| F6 | Lab sshd runs distro defaults: password auth enabled (needed once for the phone's key bootstrap) and `X11Forwarding yes` | Medium | **Machine-level recommendation** — after phone key auth is confirmed working, set `PasswordAuthentication no` and `X11Forwarding no` in `/etc/ssh/sshd_config`. This repo deliberately does not modify system sshd config (needs root; owner's call) |
| F7 | Phone SSH key (`id_ed25519_phonegui`) has no passphrase | Low | **Accepted** — deliberate one-tap-UX tradeoff. The key lives in Termux's app-private storage, protected by the Android sandbox and device lock. If the phone is shared or loss-risk matters: `ssh-keygen -p -f ~/.ssh/id_ed25519_phonegui` to add a passphrase |
| F8 | Ollama exposure | — | **Verified good** — listening on `127.0.0.1:11434` only. If agents ever run on a *different* machine than Ollama, keep it tailnet-only (bind `OLLAMA_HOST` to the tailscale interface or firewall to `100.64.0.0/10`) — never `0.0.0.0` |
| F9 | App attack surface | — | **Verified good** — single launcher activity, `allowBackup=false`, **no INTERNET permission** (the app opens no sockets; ssh in Termux does), exactly one permission (`com.termux.permission.RUN_COMMAND`, runtime-requested), no secrets in the APK or SharedPreferences |
| F10 | SSH host-key trust is TOFU (`StrictHostKeyChecking=accept-new`) | Low | **Accepted** — a MITM inside a WireGuard-authenticated tailnet requires compromising tailnet identities first. If a lab node is rebuilt/rekeyed, `ssh-keygen -R` (TROUBLESHOOTING §2) |

## Remaining gaps — owner actions

1. ~~**Repo visibility (F5)**~~ — resolved by owner decision: `snatarajan8/phone-gui`
   is **public** (2026-12-21), exposure accepted as recorded in F5 above.
2. **sshd hardening (F6):** once the phone connects by key, disable password auth and
   X11Forwarding on the lab machine.
3. **Keystore backup:** `android/keystore/phonegui.keystore` is gitignored *by design*.
   Losing it means every future APK update requires an uninstall first. Put a copy in
   your password manager / offline backup now.
4. **Tailscale is the perimeter:** keep device approval on, tailnet ACLs minimal, and
   2FA on the Tailscale account. Nothing in this repo weakens that — but everything
   depends on it.
5. **Keep secrets out of git:** `server/env/agent.env` is committed and holds only a
   dummy `ANTHROPIC_API_KEY=ollama`. If real provider credentials are ever wired in,
   put them in an untracked file (e.g. `~/.config/phonegui/secrets.env`, mode 600)
   and source it from the launcher — not from a committed file.
6. **Agent trust:** opencode runs model-directed tools and loads the plugins present in
   the user's opencode config (e.g. `@prevalentware/*`). That risk is inherent to
   running coding agents against a lab machine, is not introduced by this repo, and is
   bounded by the fact that everything the agents touch lives on machines you control.
   Claude Code's permission modes (`~/.claude/settings.json`) apply the same way.

## What this system does *not* defend against

- A **compromised phone** with Termux + Tailscale active gives an attacker the same lab
  access the owner has (inherent by design; mitigations: device lock, tailnet 2FA,
  device approval).
- A **compromised tailnet account** (mitigation: 2FA, review devices in the admin console).
- **Malicious models/plugins** — a coding agent pointed at a local model can still run
  anything the user account can; permission systems (Claude Code's, opencode's) are the
  control surface, not this repo.