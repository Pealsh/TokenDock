#!/bin/bash
# Release ビルド（-O / whole-module）を build-release/ に作り、.app のパスを出力する。
# どこにもインストール・コピーはしない。配布・常用するのはこの Release ビルド。
#
# 使い方: scripts/build-release.sh
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"

xcodegen generate > /dev/null
xcodebuild -project TokenDock.xcodeproj -scheme TokenDock -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build-release \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO -quiet

echo "$repo/build-release/Build/Products/Release/TokenDock.app"
