#!/bin/bash
# Release ビルドから配布用の zip を作る。
# dist/TokenDock-<version>.zip と dist/TokenDock-<version>.zip.sha256 を作り、
# zip のパスを標準出力に出す。
#
# 使い方: scripts/make-release.sh
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"

app_path=$("$repo/scripts/build-release.sh" | tail -n 1)

if [ ! -d "$app_path" ]; then
  echo "error: build-release.sh がアプリを作らなかった: $app_path" >&2
  exit 1
fi

version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$repo/TokenDock/App/Info.plist")

dist="$repo/dist"
mkdir -p "$dist"

zip_path="$dist/TokenDock-$version.zip"
rm -f "$zip_path" "$zip_path.sha256"

# 失敗して半端な zip / sha256 を dist/ に残さないよう、失敗時だけ掃除する。
cleanup() {
  rm -f "$zip_path" "$zip_path.sha256"
}
trap cleanup EXIT

ditto -c -k --keepParent "$app_path" "$zip_path"

(cd "$dist" && shasum -a 256 "$(basename "$zip_path")" > "$(basename "$zip_path").sha256")

trap - EXIT

echo "$zip_path"
