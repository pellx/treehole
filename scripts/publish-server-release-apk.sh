#!/usr/bin/env bash
set -euo pipefail

# Manual signed Android release. This command updates main, builds split and
# universal APKs, verifies the certificate and publishes one immutable version
# plus the physical latest directory on the production resource server.
REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_ROOT="${TREEHOLE_BUILD_ROOT:-/opt/treehole/production/runtime/flutter-build}"
DOWNLOAD_ROOT="${TREEHOLE_RELEASE_ROOT:-/opt/treehole/production/storage/flutter_app_version}"
SIGNING_ENV="${TREEHOLE_SIGNING_ENV:-$BUILD_ROOT/signing/android-release.env}"
REMOTE="${TREEHOLE_GIT_REMOTE:-origin}"
BRANCH="${TREEHOLE_GIT_BRANCH:-main}"
EXPECTED_CERT="${TREEHOLE_RELEASE_CERT_SHA256:-8840c389371435931a7f6a5bbbbb1ee4268e0fd0d1c9ac9a001f2fa640cc4bc3}"
FLUTTER_BIN="${FLUTTER_BIN:-$BUILD_ROOT/sdk/flutter/bin/flutter}"
ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-$BUILD_ROOT/android-sdk}"
PUB_CACHE="${PUB_CACHE:-$BUILD_ROOT/cache/pub}"
GRADLE_USER_HOME="${GRADLE_USER_HOME:-$BUILD_ROOT/cache/gradle}"

cd "$REPO_ROOT"
test "$(git symbolic-ref --quiet --short HEAD)" = "$BRANCH"
if [[ -n "$(git status --porcelain)" ]]; then
  echo '工作区存在未提交或未跟踪文件，已停止以保护本地内容' >&2
  git status --short >&2
  exit 1
fi
test -r "$SIGNING_ENV"
# shellcheck disable=SC1090
source "$SIGNING_ENV"
for name in STORE_FILE STORE_PASSWORD KEY_ALIAS KEY_PASSWORD; do
  [[ -n "${!name:-}" ]] || { echo "签名配置缺少 $name" >&2; exit 1; }
done
test -f "$STORE_FILE"

if [[ -f "$HOME/.ssh/treehole-flutter-prod-deploy" ]]; then
  export GIT_SSH_COMMAND="ssh -i $HOME/.ssh/treehole-flutter-prod-deploy -o IdentitiesOnly=yes"
fi
git fetch --prune "$REMOTE" "$BRANCH"
git merge --ff-only "$REMOTE/$BRANCH"

SPEC="$(awk '/^version:/{print $2; exit}' pubspec.yaml)"
VERSION="${SPEC%%+*}"
BUILD_NUMBER="${SPEC##*+}"
RELEASE_DIR="$DOWNLOAD_ROOT/v$VERSION"
LATEST_DIR="$DOWNLOAD_ROOT/latest"
test ! -e "$RELEASE_DIR"
mkdir -p "$BUILD_ROOT/cache" "$PUB_CACHE" "$GRADLE_USER_HOME" "$RELEASE_DIR" lib/config

cleanup() {
  rm -f android/key.properties
  if [[ -n "${LOCK_BACKUP:-}" && -f "$LOCK_BACKUP" ]]; then
    cp "$LOCK_BACKUP" pubspec.lock
    rm -f "$LOCK_BACKUP"
  fi
  git restore -- analysis_options.yaml 2>/dev/null || true
}
trap cleanup EXIT

LOCK_BACKUP=""
if [[ -f pubspec.lock ]]; then
  LOCK_BACKUP="$(mktemp)"
  cp pubspec.lock "$LOCK_BACKUP"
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
cat > android/key.properties <<EOF
storeFile=$STORE_FILE
storePassword=$STORE_PASSWORD
keyAlias=$KEY_ALIAS
keyPassword=$KEY_PASSWORD
EOF
chmod 600 android/key.properties

export ANDROID_HOME="$ANDROID_SDK_ROOT" ANDROID_SDK_ROOT PUB_CACHE GRADLE_USER_HOME
export FLUTTER_SUPPRESS_ANALYTICS=true
export PATH="$(dirname "$FLUTTER_BIN"):$ANDROID_SDK_ROOT/platform-tools:$ANDROID_SDK_ROOT/cmdline-tools/latest/bin:$PATH"
"$FLUTTER_BIN" pub get --no-example
OUT="build/app/outputs/flutter-apk"
"$FLUTTER_BIN" build apk --release --split-per-abi --no-pub

AAPT_BIN="$(find "$ANDROID_SDK_ROOT/build-tools" -name aapt | sort -V | tail -1)"
APKSIGNER_BIN="$(find "$ANDROID_SDK_ROOT/build-tools" -name apksigner | sort -V | tail -1)"
for abi in armeabi-v7a arm64-v8a x86_64; do
  src="$OUT/app-$abi-release.apk"
  dst="$RELEASE_DIR/treehole-v$VERSION-$abi.apk"
  test -s "$src"
  cp "$src" "$dst"
done
if [[ "${TREEHOLE_BUILD_UNIVERSAL:-0}" == "1" ]]; then
  "$FLUTTER_BIN" build apk --release --no-pub
  cp "$OUT/app-release.apk" "$RELEASE_DIR/treehole-v$VERSION-all.apk"
fi

for abi in armeabi-v7a arm64-v8a x86_64; do
  apk="$RELEASE_DIR/treehole-v$VERSION-$abi.apk"
  cert="$($APKSIGNER_BIN verify --print-certs "$apk" 2>&1 | sed -n 's/^Signer #1 certificate SHA-256 digest: //p' | tr -d ':[:space:]' | tr '[:upper:]' '[:lower:]')"
  test "$cert" = "$EXPECTED_CERT"
  offset=0
  case "$abi" in armeabi-v7a) offset=1000 ;; arm64-v8a) offset=2000 ;; x86_64) offset=3000 ;; esac
  expected_code=$((BUILD_NUMBER * 10000 + offset))
  "$AAPT_BIN" dump badging "$apk" | grep -Eq "package: name='com\\.example\\.treehole' versionCode='$expected_code' versionName='$VERSION'"
done

python3 - "$VERSION" "$BUILD_NUMBER" "release-manifests/v$VERSION.json" "$RELEASE_DIR/version.json" "$RELEASE_DIR" <<'PY'
import datetime as dt, hashlib, json, pathlib, sys
version, build, manifest, output, root = sys.argv[1:]
source = json.loads(pathlib.Path(manifest).read_text(encoding='utf-8'))
files = []
for path in sorted(pathlib.Path(root).glob(f'treehole-v{version}-*.apk')):
    files.append({'name': path.name, 'size': path.stat().st_size, 'sha256': hashlib.sha256(path.read_bytes()).hexdigest()})
result = dict(source)
result.update({'schema': 1, 'version': version, 'build': int(build), 'download_directory': f'v{version}', 'files': files, 'generated_at': dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()})
pathlib.Path(output).write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
with (pathlib.Path(root) / 'SHA256SUMS').open('w', encoding='ascii') as handle:
    for item in files: handle.write(f"{item['sha256']}  {item['name']}\n")
    handle.write(f"{hashlib.sha256(pathlib.Path(output).read_bytes()).hexdigest()}  version.json\n")
PY
chmod 600 "$RELEASE_DIR"/*

LATEST_STAGE="$DOWNLOAD_ROOT/.incoming-latest-$VERSION-$$"
mkdir -p "$LATEST_STAGE"
for abi in armeabi-v7a arm64-v8a x86_64; do
  ln "$RELEASE_DIR/treehole-v$VERSION-$abi.apk" "$LATEST_STAGE/treehole-$abi.apk"
done
ln "$RELEASE_DIR/version.json" "$LATEST_STAGE/version.json"
mkdir -p "$LATEST_DIR"
for abi in armeabi-v7a arm64-v8a x86_64; do mv -f "$LATEST_STAGE/treehole-$abi.apk" "$LATEST_DIR/treehole-$abi.apk"; done
mv -f "$LATEST_STAGE/version.json" "$LATEST_DIR/version.json"
rmdir "$LATEST_STAGE"

printf 'release=%s\nsource=%s\narm64=%s\nlatest=%s\n' "$VERSION" "$(git rev-parse HEAD)" "$RELEASE_DIR/treehole-v$VERSION-arm64-v8a.apk" "$LATEST_DIR/treehole-arm64-v8a.apk"
