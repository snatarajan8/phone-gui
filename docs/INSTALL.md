# Install guide

Two sides to install: the **lab machine** (server pieces + build the APK) and the
**phone**. Everything here is idempotent — re-running setup scripts is safe.

Verified against: Samsung Galaxy S24 Ultra (Android 14+), amd-halo (Linux, Tailscale
tailnet member), Ollama 0.40.25, opencode 1.18.27, Claude Code, Termux (F-Droid build).

---

## Part 1 — Lab machine (one time)

### 1.1 Server setup

```bash
cd ~/Desktop/Shyam/Work/phone-gui   # or wherever this repo lives
server/setup.sh
server/verify.sh                     # all checks should PASS
```

`setup.sh` installs `~/bin/lab-{claude,opencode,shell}`, writes
`~/.config/phonegui/agent.env` (Claude → Ollama wiring), and merges the
`ollama-local` provider into `~/.config/opencode/opencode.jsonc` (your existing
config is backed up first).

### 1.2 Build the APK

```bash
android/build.sh
# → android/build/PhoneGUI.apk
```

First run downloads a pinned toolchain (~450 MB: Temurin JDK 17, Android platform 34,
build-tools 34) into the gitignored `android/.toolchain/`. Subsequent builds are fast.
The signing keystore `android/keystore/phonegui.keystore` is generated once and
**gitignored — back it up** (copy it somewhere safe) or future APK updates will
require an uninstall first (see [ADR-0004](adr/0004-build-toolchain.md)).

### 1.3 Building on ARM64 (including Termux on the phone)

Google's Linux Android SDK ships `aapt2` and `zipalign` as **x86_64-only** ELF
binaries — there is no arm64 Linux build-tools package (verified against the SDK
repo). Everything else in the pipeline (JDK, `sdkmanager`, `d8`, `apksigner`,
`javac`, `keytool`) is Java and runs natively on aarch64; `build.sh` now detects
the host arch, fetches the matching JDK, and prints guidance instead of a cryptic
ELF-loader error when the two native tools can't execute.

Your options, in order of sanity:

1. **Build on any x86_64 Linux machine** (e.g. amd-halo). The APK is arch-neutral
   (pure dex, no native libraries), so one build installs on every Android device.
   This is why the quick start builds on the lab server.
2. **Build in an amd64 container** on the ARM64 host (qemu emulation, transparent):
   ```bash
   # from the repo root, on the ARM64 machine:
   podman run --rm -it --platform linux/amd64 -v "$PWD:/src" -w /src \
     docker.io/library/ubuntu:24.04 \
     bash -c 'apt-get update && apt-get install -y curl python3 && ./android/build.sh'
   ```
   (`docker run` works identically. The gitignored `.toolchain/` cache lives on the
   mounted volume, so rebuilds after the first are fast.)
3. **qemu-user with a full x86_64 sysroot** on bare metal — advanced, deliberately
   not automated.

On an **unrooted phone** (Termux on the S24) there is no way to run the x86_64 SDK
tools natively — Android won't exec foreign-arch binaries without root-controlled
binfmt/qemu. Use option 1 or 2 from a computer, then install the APK on the phone
(Part 2). The phone never needs to *build* anything: it only needs `phone/setup-termux.sh`
and the APK file.

---

## Part 2 — Phone (one time)

### 2.1 Tailscale

Install the **Tailscale** app (Play Store), log into your tailnet, and make sure the
phone shows as online (it was a tailnet member before — `shyams-s24-ultra`). The lab
machine must be reachable: `tailscale status` on amd-halo should list the phone.

### 2.2 Termux

Install **Termux from F-Droid** (or its GitHub releases) — *not* the Play Store build,
which is abandoned and may use a different package id. The app talks to the
`com.termux` package specifically.

### 2.3 One-time Termux setup

Copy `phone/setup-termux.sh` to the phone (see 2.4 for transfer options), then inside
Termux:

```bash
bash setup-termux.sh
```

It installs `openssh`, generates `~/.ssh/id_ed25519_phonegui`, writes an ssh config
entry (`Host phonegui-lab`), and pushes the public key to the lab machine (it will ask
for your lab password once, unless key auth already works). Defaults: host `amd-halo`
(MagicDNS), user `manicmessiah` — override with `PHONEGUI_HOST=… PHONEGUI_USER=…`.

If password auth is disabled on the lab machine, the script prints the public key and
manual instructions — paste it into `~/.ssh/authorized_keys` on the lab via any access
you already have (or ask Claude to add it for you).

### 2.4 Transfer the APK to the phone

Pick whichever is convenient:

- **From GitHub Releases (public repo, no auth):** open
  `https://github.com/snatarajan8/phone-gui/releases/latest/download/PhoneGUI.apk`
  in the phone's browser (or `curl -L` in Termux). That URL always serves the newest
  release asset — bookmark it once and future APK updates arrive the same way.
- **From Termux (after key auth works):** the setup script writes a `phonegui-lab`
  ssh alias, so you can pull the APK straight to the phone:
  `scp phonegui-lab:/home/manicmessiah/Desktop/Shyam/Work/phone-gui/android/build/PhoneGUI.apk ~/downloads/`
  (adjust the path if the repo lives elsewhere; `scp` reuses the alias's identity file
  and host-key settings from `~/.ssh/config`)
- **From a browser (no auth needed):** on the lab run
  `python3 -m http.server 8000 --directory android/build` then open
  `http://100.100.11.56:8000/PhoneGUI.apk` (the Tailscale IPv4 of the lab machine)
  on the phone and download it.
- **adb over USB:** `adb install -r PhoneGUI.apk` from any machine with adb + the phone
  in debug mode.

### 2.5 Install

Open the APK from the download notification / Files app. Android will warn about
installing from an unknown source — allow it for that source, install, done. The app
asks for no other permissions besides the Termux run-command permission (requested on
first button tap).

---

## Part 3 — Use

1. Tap **Claude** → Termux opens, sshes to the lab, attaches to tmux session
   `phonegui-claude` running Claude Code against Ollama.
2. Tap **opencode** → same, session `phonegui-opencode`, model pinned to
   `ollama-local/qwen4:35b-a3b`.
3. **Shell** → plain interactive shell on the lab machine (`phonegui-shell`).

Lock the phone, walk away, come back later: the sessions live on the lab machine.
Re-tapping attaches to the same tmux session.

### Verify from the phone (optional)

In Termux: `ssh phonegui-lab 'echo ok'` should print `ok` without a password prompt.
On the lab: `server/verify.sh` re-checks the whole chain.

---

## Updating

- **App changes:** edit, bump `versionCode`/`versionName` in
  `android/app/src/main/AndroidManifest.xml`, re-run `android/build.sh`, reinstall
  (same keystore → installs as an update).
- **Model changes:** edit `server/env/agent.env` / `server/merge_opencode_config.py`,
  re-run `server/setup.sh`.
- **opencode/Claude upgrades:** the `ollama-local` provider uses opencode's *deprecated*
  `provider` config key (still honoured in 1.18.27, verified empirically). If a future
  opencode drops it, migrate to the `providers` key shape — see
  [ADR-0002](adr/0002-model-backend-ollama.md).