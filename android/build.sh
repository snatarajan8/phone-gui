#!/usr/bin/env bash
#
# Build PhoneGUI.apk without Gradle (ADR-0004).
#
# First run bootstraps a pinned toolchain into android/.toolchain/ (gitignored):
# Temurin JDK 17, Android cmdline-tools, platform 34, build-tools 34.0.0.
# Output: android/build/PhoneGUI.apk, signed with android/keystore/phonegui.keystore
# (generated once on first build — back it up or updates need an uninstall).
#
# Env overrides:
#   PHONEGUI_TOOLCHAIN        toolchain dir (default: <repo>/android/.toolchain)
#   PHONEGUI_VERSION_CODE     APK versionCode (default: 1)
#   PHONEGUI_VERSION_NAME     APK versionName (default: 1.0.0)
#   PHONEGUI_SKIP_TOOLCHAIN=1 skip downloads; use system java + existing toolchain
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLCHAIN="${PHONEGUI_TOOLCHAIN:-$HERE/.toolchain}"
SDK="$TOOLCHAIN/android-sdk"
BUILD="$HERE/build"
SRC="$HERE/app/src/main"

PLATFORM="android-34"
BUILD_TOOLS_VERSION="34.0.0"
CMDLINE_TOOLS_BUILD="11076708"
CMDLINE_TOOLS_URL="https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_TOOLS_BUILD}_latest.zip"

VERSION_CODE="${PHONEGUI_VERSION_CODE:-1}"
VERSION_NAME="${PHONEGUI_VERSION_NAME:-1.0.0}"

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# Host architecture. Google's Linux Android SDK ships aapt2/zipalign as x86_64-only
# ELF binaries — there is no arm64 Linux build-tools package (verified against the
# SDK repo XML and readelf). The JDK and every Java-based tool (sdkmanager, d8,
# apksigner, javac, keytool) is arch-neutral, so we fetch the JDK matching the host
# and gate the two native tools on aarch64 below. See docs/INSTALL.md §1.3.
HOST_ARCH="$(uname -m)"
case "$HOST_ARCH" in
  x86_64|amd64)  JDK_ARCH="x64" ;;
  aarch64|arm64) JDK_ARCH="aarch64" ;;
  *) die "unsupported host architecture '$HOST_ARCH' — build on x86_64 or in an amd64 container (docs/INSTALL.md §1.3)" ;;
esac
JDK_URL="https://api.adoptium.net/v3/binary/latest/17/ga/linux/${JDK_ARCH}/jdk/hotspot/normal/eclipse"

command -v python3 >/dev/null 2>&1 || die "python3 is required (zip handling)"
command -v curl >/dev/null 2>&1 || die "curl is required"

mkdir -p "$TOOLCHAIN" "$BUILD"

# ------------------------------------------------------------ 1. JDK >= 17
JDK_DIR="$TOOLCHAIN/jdk"
need_jdk=1
if command -v java >/dev/null 2>&1; then
  m="$(java -version 2>&1 | head -n1 | sed -E 's/.*version "([0-9]+).*/\1/')"
  case "$m" in ''|*[!0-9]*) m=0 ;; esac
  [ "$m" -ge 17 ] && need_jdk=0
fi
if [ "$need_jdk" = 1 ] && [ -z "${PHONEGUI_SKIP_TOOLCHAIN:-}" ]; then
  log "Bootstrapping Temurin JDK 17 (~190 MB)"
  if [ ! -x "$JDK_DIR/bin/java" ]; then
    curl -fL --retry 3 -o "$TOOLCHAIN/jdk17.tar.gz" "$JDK_URL"
    mkdir -p "$JDK_DIR"
    tar -xzf "$TOOLCHAIN/jdk17.tar.gz" -C "$JDK_DIR" --strip-components=1
  fi
fi
if [ -x "$JDK_DIR/bin/java" ]; then
  export JAVA_HOME="$JDK_DIR"
  export PATH="$JAVA_HOME/bin:$PATH"
fi
command -v java >/dev/null 2>&1 || die "no usable java found"
log "java: $(java -version 2>&1 | head -n1)"

# ------------------------------------------- 2. Android SDK packages (pinned)
SDKMANAGER="$SDK/cmdline-tools/latest/bin/sdkmanager"
if [ ! -f "$SDKMANAGER" ]; then
  log "Bootstrapping Android cmdline-tools"
  curl -fL --retry 3 -o "$TOOLCHAIN/cmdline-tools.zip" "$CMDLINE_TOOLS_URL"
  rm -rf "$TOOLCHAIN/ct-tmp"
  python3 -m zipfile -e "$TOOLCHAIN/cmdline-tools.zip" "$TOOLCHAIN/ct-tmp"
  mkdir -p "$SDK/cmdline-tools"
  rm -rf "$SDK/cmdline-tools/latest"
  mv "$TOOLCHAIN/ct-tmp/cmdline-tools" "$SDK/cmdline-tools/latest"
fi
# python zipfile extraction does not preserve exec bits — restore them
chmod +x "$SDK/cmdline-tools/latest/bin/"* 2>/dev/null || true
if [ -z "${PHONEGUI_SKIP_TOOLCHAIN:-}" ]; then
  log "Installing platform $PLATFORM + build-tools $BUILD_TOOLS_VERSION"
  yes 2>/dev/null | "$SDKMANAGER" --sdk_root="$SDK" --licenses >/dev/null 2>&1 || true
  "$SDKMANAGER" --sdk_root="$SDK" "platforms;$PLATFORM" "build-tools;$BUILD_TOOLS_VERSION" >/dev/null
fi

ANDROID_JAR="$SDK/platforms/$PLATFORM/android.jar"
BT="$SDK/build-tools/$BUILD_TOOLS_VERSION"
[ -f "$ANDROID_JAR" ] || die "missing $ANDROID_JAR — run without PHONEGUI_SKIP_TOOLCHAIN"
chmod +x "$BT"/* 2>/dev/null || true   # sdkmanager extraction may drop exec bits too
[ -x "$BT/aapt2" ] || die "missing build-tools $BUILD_TOOLS_VERSION"

# On aarch64 the SDK's native tools (aapt2, zipalign) cannot execute — probe early
# and hand the user the supported paths instead of a cryptic loader error.
if [ "$JDK_ARCH" = "aarch64" ] && ! "$BT/aapt2" version >/dev/null 2>&1; then
  cat >&2 <<'GUIDE'
error: aapt2 and zipalign from the Android SDK are x86_64-only binaries — Google
publishes no arm64 Linux build-tools — so they cannot execute natively on this
aarch64 host. Supported ways to produce PhoneGUI.apk:

  1. Build on any x86_64 Linux machine (e.g. your lab server). The APK itself is
     arch-neutral (pure dex, no native libs) and installs on any Android device.

  2. Build in an amd64 container on this host (qemu emulation, transparent):
       podman run --rm -it --platform linux/amd64 -v "$PWD:/src" -w /src \
         docker.io/library/ubuntu:24.04 \
         bash -c 'apt-get update && apt-get install -y curl python3 && ./android/build.sh'
     (docker run works identically; the gitignored .toolchain/ cache lives on the
     mounted volume, so rebuilds after the first are fast)

  3. qemu-user with a full x86_64 sysroot (advanced; deliberately not automated).

See docs/INSTALL.md §1.3 "Building on ARM64" for the full explanation.
GUIDE
  exit 1
fi

# ------------------------------------------------------------- 3. resources
log "aapt2 compile + link"
rm -rf "$BUILD/gen" "$BUILD/classes" "$BUILD/dex"
mkdir -p "$BUILD/gen" "$BUILD/classes" "$BUILD/dex"
"$BT/aapt2" compile --dir "$SRC/res" -o "$BUILD/res.zip"
"$BT/aapt2" link -o "$BUILD/app-unsigned.apk" -I "$ANDROID_JAR" \
  --manifest "$SRC/AndroidManifest.xml" "$BUILD/res.zip" --java "$BUILD/gen" \
  --version-code "$VERSION_CODE" --version-name "$VERSION_NAME"

# ---------------------------------------------------------------- 4. javac
log "javac"
find "$SRC/java" "$BUILD/gen" -name '*.java' > "$BUILD/sources.txt"
# shellcheck disable=SC2046
javac -source 8 -target 8 -encoding UTF-8 -nowarn \
  -bootclasspath "$ANDROID_JAR" -classpath "$ANDROID_JAR" \
  -d "$BUILD/classes" @"$BUILD/sources.txt"

# ------------------------------------------------------------------- 5. d8
log "d8 (dex)"
# shellcheck disable=SC2046
"$BT/d8" --min-api 26 --lib "$ANDROID_JAR" --release \
  --output "$BUILD/dex" $(find "$BUILD/classes" -name '*.class')
[ -f "$BUILD/dex/classes.dex" ] || die "d8 produced no classes.dex"

# ------------------------------------------------- 6. insert dex into apk
log "packaging"
python3 - "$BUILD/app-unsigned.apk" "$BUILD/dex/classes.dex" "$BUILD/app-unaligned.apk" <<'PY'
import sys, zipfile
src_apk, dex_path, out = sys.argv[1], sys.argv[2], sys.argv[3]
with open(dex_path, 'rb') as f:
    dex = f.read()
with zipfile.ZipFile(src_apk) as zin, zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as zout:
    for item in zin.infolist():
        zout.writestr(item, zin.read(item.filename))
    zout.writestr('classes.dex', dex)
PY

# ---------------------------------------------------- 7. align + sign
log "zipalign + apksigner"
"$BT/zipalign" -f 4 "$BUILD/app-unaligned.apk" "$BUILD/app-aligned.apk"

KS="$HERE/keystore/phonegui.keystore"
KS_PASS="${PHONEGUI_KEYSTORE_PASS:-phonegui}"   # override for a stronger key password
if [ ! -f "$KS" ]; then
  log "Generating signing keystore (gitignored — BACK IT UP, see ADR-0004)"
  mkdir -p "$HERE/keystore"
  keytool -genkeypair -keystore "$KS" -alias phonegui -keyalg RSA -keysize 2048 \
    -validity 10950 -storepass "$KS_PASS" -keypass "$KS_PASS" \
    -dname "CN=PhoneGUI, O=Home Lab" 2>/dev/null
  chmod 600 "$KS"
fi
"$BT/apksigner" sign --ks "$KS" --ks-pass "pass:$KS_PASS" --key-pass "pass:$KS_PASS" \
  --min-sdk-version 26 --out "$BUILD/PhoneGUI.apk" "$BUILD/app-aligned.apk"
"$BT/apksigner" verify "$BUILD/PhoneGUI.apk"
log "signature OK"

log "built $BUILD/PhoneGUI.apk ($(du -h "$BUILD/PhoneGUI.apk" | cut -f1), sha256 $(sha256sum "$BUILD/PhoneGUI.apk" | cut -c1-16)…)"
cat <<'EOF'

Next steps (full guide: docs/INSTALL.md):
  1. Transfer android/build/PhoneGUI.apk to the phone and install it.
  2. Phone: Tailscale app logged into the tailnet + Termux from F-Droid.
  3. Run phone/setup-termux.sh inside Termux (one time).
  4. Tap a button — first tap grants the Termux run-command permission.
EOF