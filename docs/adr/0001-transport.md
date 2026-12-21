# ADR-0001: App transport — Termux RunCommand launcher, not a built-in SSH terminal

- **Status:** Accepted
- **Date:** 2026-12-20

## Context

The goal is a phone app whose buttons give one-tap access to `claude` / `opencode`
shell sessions running on a lab machine over the network. The app must render rich
terminal TUIs (Claude Code and opencode are full-screen, colour, alternate-screen,
cursor-addressed applications).

Options considered:

1. **Launcher APK → Termux `RunCommand` intent.** The app fires the documented
   intent (`com.termux.RUN_COMMAND`, extras verified against termux-app source:
   `com.termux.RUN_COMMAND_PATH`, `…_ARGUMENTS`, `…_BACKGROUND`); Termux renders the
   terminal and runs the ssh command.
2. **Self-contained APK with embedded SSH client + terminal emulator.** No Termux
   dependency, but requires vendoring an SSH library (JSch/sshj + BouncyCastle on
   Android is a known pain) *and* writing/finding a VT emulator good enough for
   ncurses-style TUIs.
3. **Termux:Widget home-screen shortcuts.** Zero custom code, but no "app" — clunky
   setup (widget config), and not what was asked for.
4. **Web terminal (ttyd/code-server) in a WebView.** More server moving parts, browser
   quirks on Android, worse key handling.

## Decision

Option 1. The APK is a thin, dependency-free launcher (~1 screen of UI); Termux provides
the terminal, ssh client, and key storage. The heavy, proven parts of the chain stay in
proven software.

## Consequences

- **Positive:** small app surface; best-in-class TUI rendering; ssh keys/config managed
  by Termux/OpenSSH; no SSH library or terminal-emulator code to maintain; the same
  chain works from any ssh client.
- **Negative:** hard dependency on Termux being installed (app detects this and shows
  install guidance); the run-command permission is `protectionLevel="dangerous"` →
  runtime prompt on first tap; Termux package id must be `com.termux` (F-Droid build —
  documented in TROUBLESHOOTING).
- The app needs **no** internet permission: it never opens a socket itself; ssh in
  Termux does, over the Tailscale VPN.

## Verification performed

Intent contract confirmed against termux-app source (master, Dec 2026): manifest
permission declaration, service component, extra key strings, default runner
`TERMINAL_SESSION`. On-device behaviour still requires a real tap test (user step).