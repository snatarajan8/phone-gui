# ADR-0003: Network and authentication — Tailscale tailnet + OpenSSH keys only

- **Status:** Accepted
- **Date:** 2026-12-20

## Context

The phone must reach sshd on the lab machine from anywhere (the point of a homelab is
that "anywhere" includes cellular). Options:

1. **Tailscale tailnet** (already deployed across the lab per
   `home-lab/decisions/tailscale-implementation.md`): WireGuard mesh, MagicDNS names,
   zero exposed ports.
2. **Tailscale Funnel** exposing ssh/http publicly: internet-reachable attack surface,
   not needed — the phone runs the Tailscale app itself.
3. **Public port-forward + WireGuard/VPN of our own:** more moving parts than Tailscale
   for a single user.

## Decision

Plain OpenSSH over the tailnet. Phone side: dedicated ed25519 key
(`~/.ssh/id_ed25519_phonegui`), `StrictHostKeyChecking=accept-new` (TOFU on first
connect), ssh config alias `phonegui-lab` written by `phone/setup-termux.sh`. Host
default is the MagicDNS name (`amd-halo`); the app Settings can switch to the node's
`100.x.y.z` IP if MagicDNS doesn't resolve on the phone. Lab side: existing sshd;
nothing is exposed beyond the tailnet.

Tailscale SSH (server-side identity auth) was considered and deferred: it needs a
tailnet policy change in the admin console (out-of-band, user action) and key auth
works with what's already deployed. It remains a drop-in alternative.

## Consequences

- **Positive:** nothing listens on the public internet; auth is a key, not a password;
  MagicDNS gives stable, IP-change-proof hostnames; consistent with the existing homelab
  security design.
- **Negative:** requires the Tailscale app on the phone to be active (button taps fail
  with ssh resolution/timeout errors when it's off — documented in TROUBLESHOOTING §2);
  TOFU host keys need manual `ssh-keygen -R` if the lab node is rekeyed.
- The app itself holds no credentials and needs no INTERNET permission — ssh in Termux
  carries everything over the VPN.