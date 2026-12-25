#!/usr/bin/env bash
set -euo pipefail

# Server-side Android build entry point. Keep SDKs and caches outside the checkout.
BUILD_ROOT="${TREEHOLE_BUILD_ROOT:-/opt/treehole/production/runtime/flutter-build}"
ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$BUILD_ROOT/android-sdk}"
PUB_CACHE="${PUB_CACHE:-$BUILD_ROOT/cache/pub}"
GRADLE_USER_HOME="${GRADLE_USER_HOME:-$BUILD_ROOT/cache/gradle}"
OUTPUT_DIR="${TREEHOLE_APK_OUTPUT_DIR:-$BUILD_ROOT/artifacts}"
API_ORIGIN="${API_ORIGIN:-https://test-tree.leisure.xin}"
MEDIA_BASE="${MEDIA_BASE:-https://test-tree.leisure.xin/upload}"
FLUTTER_BIN="${FLUTTER_BIN:-$BUILD_ROOT/sdk/flutter/bin/flutter}"
DART_BIN="${DART_BIN:-$BUILD_ROOT/sdk/flutter/bin/cache/dart-sdk/bin/dart}"
AAPT_BIN="${AAPT_BIN:-$ANDROID_SDK_ROOT/build-tools/36.0.0/aapt}"

test -x "$FLUTTER_BIN"
test -x "$DART_BIN"
test -x "$AAPT_BIN"
test -d "$ANDROID_SDK_ROOT/platforms/android-36"

export ANDROID_HOME="$ANDROID_SDK_ROOT"
export ANDROID_SDK_ROOT PUB_CACHE GRADLE_USER_HOME
export FLUTTER_SUPPRESS_ANALYTICS=true
export PATH="$(dirname "$FLUTTER_BIN"):$(dirname "$DART_BIN"):$ANDROID_SDK_ROOT/platform-tools:$ANDROID_SDK_ROOT/cmdline-tools/latest/bin:$PATH"

mkdir -p "$PUB_CACHE" "$GRADLE_USER_HOME" "$OUTPUT_DIR" lib/config
LOCK_BACKUP=""
if [[ -f pubspec.lock ]]; then
  LOCK_BACKUP="$(mktemp)"
  cp pubspec.lock "$LOCK_BACKUP"
  trap 'cp "$LOCK_BACKUP" pubspec.lock; rm -f "$LOCK_BACKUP"' EXIT
fi
if [[ ! -s lib/config/local.dart ]]; then
  cat > lib/config/local.dart <<'DART'
import '../api/core/api_config.dart';

const kPowApiBase = ApiConfig.origin;
const kAliyunCaptchaRegion = 'cn';
const kAliyunCaptchaPrefix = 'cixk1p';
const kAliyunCaptchaSceneId = '1wr9kzfo';
DART
fi
printf 'sdk.dir=%s\n' "$ANDROID_SDK_ROOT" > android/local.properties

# Avoid resolving example packages that are unrelated to the Android app build.
"$DART_BIN" pub get --no-example
"$FLUTTER_BIN" build apk --debug --no-pub -t lib/main.dart \
  --dart-define="API_ORIGIN=$API_ORIGIN" \
  --dart-define="MEDIA_BASE=$MEDIA_BASE"

APK="build/app/outputs/flutter-apk/app-debug.apk"
SPEC="$(awk '/^version:/{print $2; exit}' pubspec.yaml)"
VERSION="${SPEC%%+*}"
BUILD_NUMBER="${SPEC##*+}"
EXPECTED_CODE="$((BUILD_NUMBER * 10000))"
test -s "$APK"
PACKAGE="$($AAPT_BIN dump badging "$APK" | sed -n "s/^package: name='\([^']*\)' versionCode='\([^']*\)' versionName='\([^']*\)'.*/\1 \2 \3/p")"
test "$PACKAGE" = "com.example.treehole.usbtest $EXPECTED_CODE $VERSION"
COMMIT="$(git rev-parse HEAD)"
TARGET="$OUTPUT_DIR/treehole-usbtest-debug.apk"
cp "$APK" "$TARGET"
SHA256="$(sha256sum "$TARGET" | awk '{print $1}')"
cat > "$OUTPUT_DIR/version.json" <<JSON
{
  "schema": 1,
  "channel": "test",
  "version": "$VERSION",
  "build": $EXPECTED_CODE,
  "package": "com.example.treehole.usbtest",
  "source_commit": "$COMMIT",
  "file": "$(basename "$TARGET")",
  "size": $(stat -c '%s' "$TARGET"),
  "sha256": "$SHA256"
}
JSON
printf '%s  %s\n' "$SHA256" "$(basename "$TARGET")" > "$OUTPUT_DIR/SHA256SUMS"
chmod 600 "$TARGET" "$OUTPUT_DIR/version.json" "$OUTPUT_DIR/SHA256SUMS"
printf 'built=%s\nsha256=%s\noutput=%s\n' "$PACKAGE" "$SHA256" "$TARGET"
