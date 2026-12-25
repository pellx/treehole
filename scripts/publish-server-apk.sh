#!/usr/bin/env bash
set -euo pipefail

# Manual server release entry point. It only fast-forwards the Flutter checkout,
# builds a test APK, and writes the artifact into the server build area.
REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_ROOT="${TREEHOLE_BUILD_ROOT:-/opt/treehole/production/runtime/flutter-build}"
DOWNLOAD_ROOT="${TREEHOLE_APK_DOWNLOAD_ROOT:-/opt/treehole/production/storage/flutter_app_version/test}"
REMOTE="${TREEHOLE_GIT_REMOTE:-origin}"
BRANCH="${TREEHOLE_GIT_BRANCH:-main}"
PUBLIC_BASE_URL="${TREEHOLE_APK_PUBLIC_BASE_URL:-https://tree.leisure.xin/resources/releases/android/test}"
DEPLOY_KEY="${TREEHOLE_GIT_SSH_KEY:-$HOME/.ssh/treehole-flutter-prod-deploy}"

if [[ -f "$DEPLOY_KEY" ]]; then
  export GIT_SSH_COMMAND="ssh -i $DEPLOY_KEY -o IdentitiesOnly=yes"
fi

cd "$REPO_ROOT"
test "$(git symbolic-ref --quiet --short HEAD)" = "$BRANCH" \
  || { echo "当前分支不是 $BRANCH，已停止" >&2; exit 1; }

if [[ -n "$(git status --porcelain)" ]]; then
  echo '工作区存在未提交或未跟踪文件，已停止以保护本地内容' >&2
  git status --short >&2
  exit 1
fi

git fetch --prune "$REMOTE" "$BRANCH"
git merge --ff-only "$REMOTE/$BRANCH"

SPEC="$(awk '/^version:/{print $2; exit}' pubspec.yaml)"
VERSION="${SPEC%%+*}"
OUTPUT_DIR="${TREEHOLE_APK_OUTPUT_DIR:-$DOWNLOAD_ROOT/v$VERSION}"

TREEHOLE_APK_OUTPUT_DIR="$OUTPUT_DIR" \
  bash scripts/build-server-apk.sh

printf 'source=%s\n' "$(git rev-parse HEAD)"
printf 'download=%s/v%s/treehole-usbtest-debug.apk\n' "$PUBLIC_BASE_URL" "$VERSION"
printf 'output=%s\n' "$OUTPUT_DIR/treehole-usbtest-debug.apk"
