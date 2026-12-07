#!/bin/bash
# TokenDock を終了し、~/Applications と /Applications の TokenDock.app、
# および設定（defaults）を削除する。
# キーチェーンや ~/.claude、~/.codex には触れない。
#
# 使い方: scripts/uninstall.sh [--yes]
#   --yes   確認なしで削除する。
#
# 検証用の環境変数（本物の環境には影響しない）:
#   TOKENDOCK_UNINSTALL_DRY_RUN=1   実際には rm / defaults / pkill をせず、
#                                   何をするかだけ表示する。
#   TOKENDOCK_APP_DIRS=<dir>[:<dir>...]
#                                   TokenDock.app を探すディレクトリを
#                                   ~/Applications と /Applications の
#                                   代わりにこれにする。
set -euo pipefail

assume_yes=0
dry_run="${TOKENDOCK_UNINSTALL_DRY_RUN:-0}"

while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y)
      assume_yes=1
      shift
      ;;
    *)
      echo "error: 不明な引数: $1" >&2
      exit 1
      ;;
  esac
done

if [ "$dry_run" = "1" ] && [ -n "${TOKENDOCK_APP_DIRS:-}" ]; then
  IFS=':' read -r -a app_dirs <<< "$TOKENDOCK_APP_DIRS"
else
  app_dirs=("$HOME/Applications" "/Applications")
fi

# NOTE: /bin/bash 3.2（macOS 標準）の `set -u` は、空配列を
# "${arr[@]}" のまま展開すると unbound variable で abort する。
# "${arr[@]+"${arr[@]}"}" は配列が空でも何にも展開されず安全。
to_remove=()
for d in "${app_dirs[@]+"${app_dirs[@]}"}"; do
  [ -n "$d" ] || continue
  t="$d/TokenDock.app"
  if [ -e "$t" ] || [ -L "$t" ]; then
    to_remove+=("$t")
  fi
done

echo "以下を削除します:"
for t in "${to_remove[@]+"${to_remove[@]}"}"; do
  echo "  - $t"
done
echo "  - 設定: defaults delete com.pealsh.TokenDock（存在すれば）"
echo
echo "キーチェーンや ~/.claude、~/.codex には触れません。"
if [ "$dry_run" = "1" ]; then
  echo "(TOKENDOCK_UNINSTALL_DRY_RUN=1: 実際には何もしません)"
fi

if [ "$assume_yes" -ne 1 ] && [ "$dry_run" != "1" ]; then
  printf "続けますか？ [y/N] "
  read -r reply
  case "$reply" in
    y|Y|yes|YES)
      ;;
    *)
      echo "中止しました。"
      exit 0
      ;;
  esac
fi

if [ "$dry_run" = "1" ]; then
  echo "[dry-run] pkill -x TokenDock"
  for t in "${to_remove[@]+"${to_remove[@]}"}"; do
    echo "[dry-run] rm -rf $t"
  done
  echo "[dry-run] defaults delete com.pealsh.TokenDock"
  echo "完了しました（dry-run）。"
  exit 0
fi

pkill -x TokenDock 2>/dev/null || true

for t in "${to_remove[@]+"${to_remove[@]}"}"; do
  rm -rf "$t"
  echo "削除しました: $t"
done

defaults delete com.pealsh.TokenDock >/dev/null 2>&1 || true

echo "完了しました。"
