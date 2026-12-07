#!/bin/bash
# ソースから TokenDock をビルドして、指定した場所（既定: ~/Applications）に
# TokenDock.app を置き、起動する。
#
# 使い方: scripts/install.sh [--prefix <dir>] [--no-launch]
#   --prefix <dir>  インストール先のディレクトリ（既定: ~/Applications）。
#                   /Applications を指定したときだけそこに書き込む。
#   --no-launch     インストール後にアプリを起動しない。
set -euo pipefail

prefix="$HOME/Applications"
launch=1

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      prefix="$2"
      shift 2
      ;;
    --no-launch)
      launch=0
      shift
      ;;
    *)
      echo "error: 不明な引数: $1" >&2
      exit 1
      ;;
  esac
done

if [ -z "$prefix" ] || [ "$prefix" = "/" ]; then
  echo "error: --prefix に空文字列や / は指定できません。" >&2
  exit 1
fi

repo=$(cd "$(dirname "$0")/.." && pwd)
cd "$repo"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "error: Xcode のコマンドラインツールが見つかりません。" >&2
  echo "  App Store から Xcode を入れたうえで、以下を実行してください:" >&2
  echo "    sudo xcode-select --switch /Applications/Xcode.app" >&2
  exit 1
fi

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen が見つかりません。" >&2
  echo "  以下で導入してください:" >&2
  echo "    brew install xcodegen" >&2
  exit 1
fi

pkill -x TokenDock 2>/dev/null || true

app_path=$("$repo/scripts/build-release.sh" | tail -n 1)

if [ ! -d "$app_path" ]; then
  echo "error: build-release.sh がアプリを作らなかった: $app_path" >&2
  exit 1
fi

mkdir -p "$prefix"
dest="$prefix/TokenDock.app"

# 失敗して半端な TokenDock.app を残さないよう、一時コピー先に展開してから
# 入れ替える。トラップで、成功しなかったときだけ一時コピーを掃除する。
tmp_dest="$prefix/.TokenDock.app.tmp.$$"
cleanup() {
  rm -rf "$tmp_dest"
}
trap cleanup EXIT

rm -rf "$tmp_dest"
cp -R "$app_path" "$tmp_dest"
rm -rf "$dest"
mv "$tmp_dest" "$dest"
trap - EXIT

echo "インストール先: $dest"

if [ "$launch" -eq 1 ]; then
  open "$dest"
fi
