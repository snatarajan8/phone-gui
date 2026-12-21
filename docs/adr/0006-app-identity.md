# ADR-0006: App identity — package, label, SDK floor, framework-only UI

- **Status:** Accepted
- **Date:** 2026-12-20

## Context

The APK is sideloaded on a personal device (Samsung Galaxy S24 Ultra). Identity
decisions affect update behaviour, build simplicity, and how it appears on the phone.

## Decision

- **Package id:** `io.github.snatarajan8.phonegui` (GitHub-conventional, tied to the
  repo owner; collision-free with Termux's `com.termux`).
- **Label:** "PhoneGUI" (matches the repo name).
- **minSdk 26 / targetSdk 34:** Android 8.0 floor covers any phone in use; adaptive
  launcher icons work natively from 26, so no raster icon pipeline is needed (the icon
  is pure XML: adaptive-icon + vector drawable).
- **Framework-only:** `android.app.Activity`, programmatic UI, no AndroidX/AppCompat,
  no external libraries. Keeps the aapt2/d8 build trivial and the APK tiny.
- **Permissions:** exactly one — `com.termux.permission.RUN_COMMAND` (runtime-requested).
- **Version:** `versionCode 1` / `1.0.0`, stamped by `build.sh` (override via
  `PHONEGUI_VERSION_CODE` / `PHONEGUI_VERSION_NAME` env).

## Consequences

- **Positive:** minimal APK, minimal build surface, no dependency drift; sideloading one
  self-signed app is a non-event on a personal device.
- **Negative:** no Play Store distribution or auto-update (by design — the app's whole
  job is reaching a private tailnet); framework-only UI is plainer than Material 3
  (acceptable for a utility launcher; themeable later if wanted).
- Changing the package id later = new app on the phone (old one must be uninstalled);
  it's cheap now and expensive after the app is in daily use, hence recorded here.