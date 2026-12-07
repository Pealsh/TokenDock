#!/bin/bash
# scripts/uninstall.sh のロジックを安全に検証する。
# /bin/bash（macOS 標準・3.2 系、set -u あり）で、
#   - TOKENDOCK_UNINSTALL_DRY_RUN=1 … rm / defaults / pkill を実行せず表示だけする
#   - TOKENDOCK_APP_DIRS … 検索するディレクトリを一時ディレクトリに差し替える
# を使い、「アプリが無い」「ある」両方のケースで実行する。
# 本物の ~/Applications や /Applications、defaults には一切触れない。
#
# 使い方: scripts/test-uninstall.sh
set -u

repo=$(cd "$(dirname "$0")/.." && pwd)
script="$repo/scripts/uninstall.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fails=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; fails=$((fails + 1)); }

# (a) アプリが無い状態でも /bin/bash 3.2 の set -u で落ちない（元のバグ:
# 空配列 "${to_remove[@]}" の展開が unbound variable で abort する）
empty_dir="$work/empty-apps"
mkdir -p "$empty_dir"
out=$(TOKENDOCK_UNINSTALL_DRY_RUN=1 TOKENDOCK_APP_DIRS="$empty_dir" /bin/bash "$script" --yes 2>&1)
code=$?
if [ $code -eq 0 ] && ! printf '%s' "$out" | grep -qi "unbound variable"; then
  pass "(a) アプリが無い状態でも unbound variable で落ちない"
else
  fail "(a) アプリが無い状態でも unbound variable で落ちない (code=$code)"
  echo "$out"
fi

# (a') アプリが無い状態でも defaults delete の行までは到達する（dry-run 表示）
if printf '%s' "$out" | grep -q "defaults delete com.pealsh.TokenDock"; then
  pass "(a') アプリが無くても defaults delete まで到達する"
else
  fail "(a') アプリが無くても defaults delete まで到達する"
  echo "$out"
fi

# (b) アプリがある状態 → dry-run で rm -rf の対象として表示される（実削除はしない）
present_dir="$work/present-apps"
mkdir -p "$present_dir/TokenDock.app"
out2=$(TOKENDOCK_UNINSTALL_DRY_RUN=1 TOKENDOCK_APP_DIRS="$present_dir" /bin/bash "$script" --yes 2>&1)
code2=$?
if [ $code2 -eq 0 ] && printf '%s' "$out2" | grep -q "$present_dir/TokenDock.app" && [ -d "$present_dir/TokenDock.app" ]; then
  pass "(b) アプリがある状態 → dry-run で対象に表示され、実際には削除されない"
else
  fail "(b) アプリがある状態 → dry-run で対象に表示され、実際には削除されない (code=$code2)"
  echo "$out2"
fi

# (c) 複数ディレクトリ（コロン区切り）にそれぞれアプリがある場合、両方が対象になる
present_dir2="$work/present-apps-2"
mkdir -p "$present_dir2/TokenDock.app"
out3=$(TOKENDOCK_UNINSTALL_DRY_RUN=1 TOKENDOCK_APP_DIRS="$present_dir:$present_dir2" /bin/bash "$script" --yes 2>&1)
if printf '%s' "$out3" | grep -q "$present_dir/TokenDock.app" && printf '%s' "$out3" | grep -q "$present_dir2/TokenDock.app"; then
  pass "(c) 複数ディレクトリのどちらのアプリも対象になる"
else
  fail "(c) 複数ディレクトリのどちらのアプリも対象になる"
  echo "$out3"
fi

echo "fails=$fails"
[ "$fails" -eq 0 ]
