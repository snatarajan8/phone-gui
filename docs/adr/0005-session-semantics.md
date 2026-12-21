# ADR-0005: Session semantics — tmux create-or-attach, server owns the environment

- **Status:** Accepted
- **Date:** 2026-12-20

## Context

Taps must be idempotent and resilient: the phone locks, cellular drops, Termux is
killed — sessions must survive and re-attach. Model wiring (env vars, provider config)
must be deterministic regardless of which shell rc files run over SSH (non-interactive
`ssh host 'cmd'` does **not** source `~/.bashrc`, so rc-file-based env is unreliable).

## Decision

- Each session type maps to exactly one tmux session name: `phonegui-claude`,
  `phonegui-opencode`, `phonegui-shell`. Launchers use `tmux new -As <name>` —
  create-if-absent, attach-if-present. One tap = your session, always.
- All agent environment lives in `~/.config/phonegui/agent.env`, and each launcher's
  tmux pane command **sources that file itself** before exec'ing the agent. The tmux
  server's inherited environment is therefore irrelevant; wiring is a property of the
  file, not of how the server was started.
- opencode's model is pinned at launch (`opencode -m ollama-local/qwen4:35b-a3b`) via
  the `PHONEGUI_OPENCODE_MODEL` override in `lab-opencode`, rather than by mutating a
  global default in the user's opencode config.
- App-side state is limited to two SharedPreferences strings (host, user) — the app
  holds no session state; tmux on the lab machine is the single source of truth.

## Consequences

- **Positive:** sessions survive everything the phone does; re-tap re-attaches; env
  changes are one file + `setup.sh`; no drift between desktop and phone sessions.
- **Negative:** session names are fixed conventions (override via `PHONEGUI_*` env in
  the launchers); if a user kills the tmux server, all sessions die with it (expected
  tmux behaviour, documented).
- `tmux new -As <name> "<cmd>"` ignores `<cmd>` when attaching to an existing session —
  that's intended: the first creator defines the session.