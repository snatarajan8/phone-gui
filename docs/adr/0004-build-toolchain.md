# ADR-0004: Build toolchain — hand-rolled aapt2/d8/apksigner pipeline, no Gradle

- **Status:** Accepted
- **Date:** 2026-12-20

## Context

The APK must be built reproducibly from this repo, ideally on the lab machine, with
minimal moving parts. The app has **zero external dependencies** (framework-only Java,
no AndroidX, no third-party libs), which makes a Gradle/AGP build disproportionate:
Gradle + AGP pulls hundreds of MB of dependencies and hides the steps that matter.

## Decision

`android/build.sh` implements the direct pipeline:

1. Bootstrap (idempotent, gitignored `android/.toolchain/`): Temurin JDK 17 (Adoptium
   API), Android cmdline-tools → `platforms;android-34` + `build-tools;34.0.0` via
   sdkmanager. Skipped if a system JDK ≥ 17 exists.
2. `aapt2 compile` (res) → `aapt2 link` (manifest + resources, generates R.java).
3. `javac -source 8 -target 8` against `android.jar`.
4. `d8 --min-api 26 --lib android.jar` → `classes.dex`, inserted into the APK (python
   zipfile — avoids a `zip` dependency).
5. `zipalign -f 4` → `apksigner sign` (v1+v2, `--min-sdk-version 26`).

Signing: a personal keystore `android/keystore/phonegui.keystore` (storepass/keypass
`phonegui`, alias `phonegui`, validity 30y) generated once on first build and
**gitignored**.

## Consequences

- **Positive:** no Gradle/AGP/maven resolution; build is ~10 transparent steps a
  maintainer can read and tweak; reproducible from a clean checkout (toolchain
  re-downloads); small APK (no AndroidX baggage).
- **Negative / risks:**
  - The keystore is not in git. **If it is lost, APK updates require uninstalling the
    old app first** (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`). Back it up — it's the only
    secret in this project and it guards your phone's update path.
  - Manual pipeline means we track SDK versions ourselves (pinned: platform 34,
    build-tools 34.0.0, cmdline-tools build 11076708, JDK 17). Upgrades are deliberate
    edits to `build.sh`.
  - No lint/test runner integration — verification is `apksigner verify` in the build
    plus on-device behaviour (documented test steps in INSTALL.md).